//! Caller-backed, allocation-free tracing heap for the freestanding Lisp core.
//!
//! This is a mechanism only. It does not create language-visible collection
//! state and does not assign meaning to handles, slots, generations or colors.
//! Every collection receives an explicit, complete root slice and caller-owned
//! gray worklist. Missing roots fail closed as OOM at the allocation boundary.
//!
//! Nodes are Copy so the collector can take a stable snapshot of one node's
//! outgoing edges before mutating slot colors. This keeps the tracing loop
//! iterative and avoids aliasing or hidden allocation.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Handle {
    index: u32,
    generation: u32,
}

impl Handle {
    /// Construct a candidate handle. Every use is validated by the arena.
    pub const fn new(index: u32, generation: u32) -> Self {
        Self { index, generation }
    }

    pub const fn index(self) -> u32 {
        self.index
    }

    pub const fn generation(self) -> u32 {
        self.generation
    }
}

/// A node reports every managed child edge. Non-managed leaves are omitted.
pub trait Trace: Copy {
    fn trace(self, visit: &mut dyn FnMut(Handle));
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GcError {
    CapacityTooLarge,
    OutOfMemory,
    StaleHandle,
    WorklistOverflow,
    CorruptFreeList,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Color {
    White,
    Gray,
    Black,
}

/// One caller-initialized slot. Fields remain private so only the arena can
/// mutate allocation, generation, free-list and tracing state.
#[derive(Clone, Copy)]
pub struct Slot<T: Copy> {
    value: Option<T>,
    generation: u32,
    next_free: Option<u32>,
    color: Color,
    retired: bool,
}

impl<T: Copy> Slot<T> {
    pub const fn empty() -> Self {
        Self {
            value: None,
            generation: 0,
            next_free: None,
            color: Color::White,
            retired: false,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RootSet<'a> {
    /// The caller guarantees that this slice contains every live external root.
    Complete(&'a [Handle]),
    /// The caller cannot prove root completeness. Collection is forbidden.
    Unknown,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct GcStats {
    /// Number of managed nodes successfully traced.
    pub visited: usize,
    /// Number of reclaimed slots returned to the reusable free list.
    pub reclaimed: usize,
    /// Number of slots retired because their generation could not advance.
    pub retired: usize,
    /// Number of reusable free slots after collection.
    pub free_slots: usize,
}

/// Stop-the-world mark/sweep arena backed entirely by caller-owned memory.
///
/// The workspace must outlive the arena. Constructing a new arena resets every
/// supplied slot; callers must therefore discard handles from any previous
/// arena using that workspace.
pub struct GcArena<'a, T: Trace> {
    slots: &'a mut [Slot<T>],
    high_water: usize,
    allocated: usize,
    free_head: Option<u32>,
    free_slots: usize,
}

impl<'a, T: Trace> GcArena<'a, T> {
    pub fn new(slots: &'a mut [Slot<T>]) -> Result<Self, GcError> {
        if slots.len() > u32::MAX as usize {
            return Err(GcError::CapacityTooLarge);
        }
        for slot in slots.iter_mut() {
            *slot = Slot::empty();
        }
        Ok(Self {
            slots,
            high_water: 0,
            allocated: 0,
            free_head: None,
            free_slots: 0,
        })
    }

    pub const fn capacity(&self) -> usize {
        self.slots.len()
    }

    pub const fn len(&self) -> usize {
        self.allocated
    }

    pub const fn is_empty(&self) -> bool {
        self.allocated == 0
    }

    pub const fn free_slots(&self) -> usize {
        self.free_slots
    }

    pub fn get(&self, handle: Handle) -> Result<&T, GcError> {
        let slot = self.slot_for(handle)?;
        slot.value.as_ref().ok_or(GcError::StaleHandle)
    }

    /// Replace a node without changing its identity or generation.
    ///
    /// Mutations are allowed between collections. Collection itself is
    /// stop-the-world; no mutator may run while collect is tracing or sweeping.
    pub fn replace(&mut self, handle: Handle, value: T) -> Result<T, GcError> {
        let slot = self.slot_for_mut(handle)?;
        slot.value.replace(value).ok_or(GcError::StaleHandle)
    }

    pub fn alloc(&mut self, value: T) -> Result<Handle, GcError> {
        if let Some(index) = self.free_head {
            let slot_index = index as usize;
            let current = self.slots.get(slot_index).ok_or(GcError::CorruptFreeList)?;
            if current.retired || current.value.is_some() {
                return Err(GcError::CorruptFreeList);
            }
            let next = current.next_free;
            self.free_head = next;

            let slot = &mut self.slots[slot_index];
            slot.next_free = None;
            slot.color = Color::White;
            slot.value = Some(value);
            self.free_slots -= 1;
            self.allocated += 1;
            return Ok(Handle::new(index, slot.generation));
        }

        if self.high_water >= self.slots.len() {
            return Err(GcError::OutOfMemory);
        }

        let index = self.high_water;
        let slot = &mut self.slots[index];
        if slot.retired || slot.value.is_some() {
            return Err(GcError::CorruptFreeList);
        }
        slot.color = Color::White;
        slot.value = Some(value);
        self.high_water += 1;
        self.allocated += 1;

        Ok(Handle::new(index as u32, slot.generation))
    }

    /// Retry an allocation after one collection, but only with a complete root
    /// set. Unknown roots preserve the deterministic OOM path without sweeping.
    pub fn alloc_with_gc(
        &mut self,
        value: T,
        roots: RootSet<'_>,
        gray: &mut [Handle],
    ) -> Result<Handle, GcError> {
        match self.alloc(value) {
            Ok(handle) => Ok(handle),
            Err(GcError::OutOfMemory) => match roots {
                RootSet::Unknown => Err(GcError::OutOfMemory),
                RootSet::Complete(roots) => {
                    self.collect_with_extra(roots, Some(value), gray)?;
                    self.alloc(value)
                }
            },
            Err(error) => Err(error),
        }
    }

    /// Collect unreachable slots. Invalid roots/edges or insufficient worklist
    /// capacity abort before sweep, so a failed mark phase never frees objects.
    pub fn collect(
        &mut self,
        roots: &[Handle],
        gray: &mut [Handle],
    ) -> Result<GcStats, GcError> {
        self.collect_with_extra(roots, None, gray)
    }

    fn collect_with_extra(
        &mut self,
        roots: &[Handle],
        extra: Option<T>,
        gray: &mut [Handle],
    ) -> Result<GcStats, GcError> {
        for slot in self.slots[..self.high_water].iter_mut() {
            if slot.value.is_some() {
                slot.color = Color::White;
            }
        }

        let mut gray_len = 0usize;
        for &root in roots {
            self.shade(root, gray, &mut gray_len)?;
        }
        if let Some(extra) = extra {
            self.shade_node(extra, gray, &mut gray_len)?;
        }

        let mut visited = 0usize;
        while gray_len > 0 {
            gray_len -= 1;
            let current = gray[gray_len];
            let node = *self.get(current)?;

            self.shade_node(node, gray, &mut gray_len)?;

            self.slots[current.index as usize].color = Color::Black;
            visited += 1;
        }

        let mut reclaimed = 0usize;
        let mut retired = 0usize;
        for index in 0..self.high_water {
            let should_reclaim = {
                let slot = &self.slots[index];
                slot.value.is_some() && slot.color == Color::White
            };
            if !should_reclaim {
                continue;
            }

            self.allocated -= 1;
            let slot_generation = self.slots[index].generation;
            {
                let slot = &mut self.slots[index];
                slot.value = None;
                slot.color = Color::White;
                slot.next_free = None;
            }

            if slot_generation == u32::MAX {
                self.slots[index].retired = true;
                retired += 1;
            } else {
                let next = self.free_head;
                let slot = &mut self.slots[index];
                slot.generation += 1;
                slot.next_free = next;
                self.free_head = Some(index as u32);
                self.free_slots += 1;
                reclaimed += 1;
            }
        }

        Ok(GcStats {
            visited,
            reclaimed,
            retired,
            free_slots: self.free_slots,
        })
    }

    fn shade_node(
        &mut self,
        node: T,
        gray: &mut [Handle],
        gray_len: &mut usize,
    ) -> Result<(), GcError> {
        let mut trace_error = None;
        node.trace(&mut |child| {
            if trace_error.is_none() {
                trace_error = self.shade(child, gray, gray_len).err();
            }
        });
        match trace_error {
            Some(error) => Err(error),
            None => Ok(()),
        }
    }

    fn shade(
        &mut self,
        handle: Handle,
        gray: &mut [Handle],
        gray_len: &mut usize,
    ) -> Result<(), GcError> {
        let index = handle.index as usize;
        if index >= self.high_water {
            return Err(GcError::StaleHandle);
        }

        let slot = &mut self.slots[index];
        if slot.retired || slot.value.is_none() || slot.generation != handle.generation {
            return Err(GcError::StaleHandle);
        }
        if slot.color != Color::White {
            return Ok(());
        }
        if *gray_len >= gray.len() {
            return Err(GcError::WorklistOverflow);
        }

        slot.color = Color::Gray;
        gray[*gray_len] = handle;
        *gray_len += 1;
        Ok(())
    }

    fn slot_for(&self, handle: Handle) -> Result<&Slot<T>, GcError> {
        let index = handle.index as usize;
        if index >= self.high_water {
            return Err(GcError::StaleHandle);
        }
        let slot = &self.slots[index];
        if slot.retired || slot.value.is_none() || slot.generation != handle.generation {
            return Err(GcError::StaleHandle);
        }
        Ok(slot)
    }

    fn slot_for_mut(&mut self, handle: Handle) -> Result<&mut Slot<T>, GcError> {
        let index = handle.index as usize;
        if index >= self.high_water {
            return Err(GcError::StaleHandle);
        }
        let slot = &mut self.slots[index];
        if slot.retired || slot.value.is_none() || slot.generation != handle.generation {
            return Err(GcError::StaleHandle);
        }
        Ok(slot)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Clone, Copy)]
    struct Node {
        children: [Option<Handle>; 2],
        payload: u8,
    }

    impl Node {
        const fn leaf(payload: u8) -> Self {
            Self {
                children: [None, None],
                payload,
            }
        }

        const fn branch(left: Handle, right: Option<Handle>, payload: u8) -> Self {
            Self {
                children: [Some(left), right],
                payload,
            }
        }
    }

    impl Trace for Node {
        fn trace(self, visit: &mut dyn FnMut(Handle)) {
            for child in self.children.iter().flatten() {
                visit(*child);
            }
        }
    }

    fn workspace<const N: usize>() -> [Slot<Node>; N] {
        [Slot::empty(); N]
    }

    #[test]
    fn rooted_graph_survives_and_unreachable_slot_is_reused() {
        let mut slots = workspace::<3>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let leaf = arena.alloc(Node::leaf(1)).unwrap();
        let root = arena.alloc(Node::branch(leaf, None, 2)).unwrap();
        let dead = arena.alloc(Node::leaf(9)).unwrap();
        let mut gray = [Handle::new(0, 0); 3];

        let stats = arena.collect(&[root], &mut gray).unwrap();

        assert_eq!(stats.visited, 2);
        assert_eq!(stats.reclaimed, 1);
        assert_eq!(arena.get(root).unwrap().payload, 2);
        assert_eq!(arena.get(leaf).unwrap().payload, 1);
        assert!(matches!(arena.get(dead), Err(GcError::StaleHandle)));

        let reused = arena.alloc(Node::leaf(7)).unwrap();
        assert_eq!(reused.index(), dead.index());
        assert_ne!(reused.generation(), dead.generation());
        assert_eq!(arena.get(reused).unwrap().payload, 7);
        assert!(matches!(arena.get(dead), Err(GcError::StaleHandle)));
    }

    #[test]
    fn cycles_are_traced_once_without_recursion() {
        let mut slots = workspace::<2>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let left = arena.alloc(Node::leaf(1)).unwrap();
        let right = arena.alloc(Node::leaf(2)).unwrap();
        arena.replace(left, Node::branch(right, None, 1)).unwrap();
        arena.replace(right, Node::branch(left, None, 2)).unwrap();
        let mut gray = [Handle::new(0, 0); 2];

        let stats = arena.collect(&[left], &mut gray).unwrap();

        assert_eq!(stats.visited, 2);
        assert_eq!(stats.reclaimed, 0);
        assert_eq!(arena.get(left).unwrap().payload, 1);
        assert_eq!(arena.get(right).unwrap().payload, 2);
    }

    #[test]
    fn allocation_collects_once_then_retries() {
        let mut slots = workspace::<3>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let root = arena.alloc(Node::leaf(1)).unwrap();
        let _dead_a = arena.alloc(Node::leaf(2)).unwrap();
        let _dead_b = arena.alloc(Node::leaf(3)).unwrap();
        let mut gray = [Handle::new(0, 0); 3];

        let created = arena
            .alloc_with_gc(Node::leaf(4), RootSet::Complete(&[root]), &mut gray)
            .unwrap();

        assert_eq!(arena.get(root).unwrap().payload, 1);
        assert_eq!(arena.get(created).unwrap().payload, 4);
        assert_eq!(arena.len(), 2);
        assert_eq!(arena.free_slots(), 1);
    }

    #[test]
    fn pending_allocation_value_is_a_temporary_root() {
        let mut slots = workspace::<2>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let child = arena.alloc(Node::leaf(1)).unwrap();
        let dead = arena.alloc(Node::leaf(2)).unwrap();
        let mut gray = [Handle::new(0, 0); 2];

        let parent = arena
            .alloc_with_gc(
                Node::branch(child, None, 3),
                RootSet::Complete(&[]),
                &mut gray,
            )
            .unwrap();

        assert_eq!(arena.get(child).unwrap().payload, 1);
        assert_eq!(arena.get(parent).unwrap().payload, 3);
        assert!(matches!(arena.get(dead), Err(GcError::StaleHandle)));
    }

    #[test]
    fn live_set_exhaustion_returns_deterministic_oom() {
        let mut slots = workspace::<2>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let first = arena.alloc(Node::leaf(1)).unwrap();
        let second = arena.alloc(Node::leaf(2)).unwrap();
        let mut gray = [Handle::new(0, 0); 2];

        let result = arena.alloc_with_gc(
            Node::leaf(3),
            RootSet::Complete(&[first, second]),
            &mut gray,
        );

        assert!(matches!(result, Err(GcError::OutOfMemory)));
        assert_eq!(arena.len(), 2);
        assert_eq!(arena.get(first).unwrap().payload, 1);
        assert_eq!(arena.get(second).unwrap().payload, 2);
    }

    #[test]
    fn unknown_roots_never_trigger_collection() {
        let mut slots = workspace::<2>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let keep = arena.alloc(Node::leaf(1)).unwrap();
        let dead_but_not_proved_dead = arena.alloc(Node::leaf(2)).unwrap();
        let mut gray = [Handle::new(0, 0); 2];

        let result = arena.alloc_with_gc(Node::leaf(3), RootSet::Unknown, &mut gray);

        assert!(matches!(result, Err(GcError::OutOfMemory)));
        assert_eq!(arena.get(keep).unwrap().payload, 1);
        assert_eq!(arena.get(dead_but_not_proved_dead).unwrap().payload, 2);
        assert_eq!(arena.len(), 2);
    }

    #[test]
    fn invalid_child_aborts_before_sweep() {
        let mut slots = workspace::<2>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let root = arena.alloc(Node::branch(Handle::new(99, 0), None, 1)).unwrap();
        let otherwise_dead = arena.alloc(Node::leaf(2)).unwrap();
        let mut gray = [Handle::new(0, 0); 2];

        let result = arena.collect(&[root], &mut gray);

        assert!(matches!(result, Err(GcError::StaleHandle)));
        assert_eq!(arena.len(), 2);
        assert_eq!(arena.get(otherwise_dead).unwrap().payload, 2);
    }

    #[test]
    fn insufficient_worklist_aborts_before_sweep() {
        let mut slots = workspace::<2>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let root = arena.alloc(Node::leaf(1)).unwrap();
        let otherwise_dead = arena.alloc(Node::leaf(2)).unwrap();

        let result = arena.collect(&[root], &mut []);

        assert!(matches!(result, Err(GcError::WorklistOverflow)));
        assert_eq!(arena.len(), 2);
        assert_eq!(arena.get(otherwise_dead).unwrap().payload, 2);
    }

    #[test]
    fn generation_exhaustion_retires_instead_of_wrapping() {
        let mut slots = workspace::<1>();
        let mut arena = GcArena::new(&mut slots).unwrap();
        let original = arena.alloc(Node::leaf(1)).unwrap();
        arena.slots[original.index() as usize].generation = u32::MAX;
        let last_generation = Handle::new(original.index(), u32::MAX);
        let mut gray = [Handle::new(0, 0); 1];

        let stats = arena.collect(&[], &mut gray).unwrap();

        assert_eq!(stats.retired, 1);
        assert_eq!(stats.free_slots, 0);
        assert!(matches!(
            arena.alloc(Node::leaf(2)),
            Err(GcError::OutOfMemory)
        ));
        assert!(matches!(arena.get(last_generation), Err(GcError::StaleHandle)));
    }
}
