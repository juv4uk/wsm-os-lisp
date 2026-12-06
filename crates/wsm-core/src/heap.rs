//! no_std, allocation-free managed pair heap for the WSM substrate.
//!
//! This module is a mechanism slice, not a language surface. It provides
//! generation-checked object handles, exact caller-declared roots, an
//! iterative tri-colour mark phase, and free-list reuse. It is deliberately
//! not wired into the production evaluator or the assembly runtime until the
//! compiler/runtime root protocol is complete.

const NO_SLOT: u32 = u32::MAX;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ObjectId {
    slot: u32,
    generation: u32,
}

impl ObjectId {
    pub const fn slot(self) -> u32 {
        self.slot
    }

    pub const fn generation(self) -> u32 {
        self.generation
    }
}

/// A field is either an immediate value owned by the caller or an edge to
/// another managed object. Immediate values never participate in tracing.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Edge {
    Immediate,
    Reference(ObjectId),
}

/// First admitted managed representation. New variants require an exact
/// child-edge rule and their own reachability/falsifier tests before admission.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Object {
    Pair { car: Edge, cdr: Edge },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Color {
    White,
    Gray,
    Black,
}

/// Caller-provided storage. An array can be initialized with
/// [HeapSlot::EMPTY; N]; the heap resets every slot when constructed.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct HeapSlot {
    generation: u32,
    color: Color,
    next_free: Option<u32>,
    object: Option<Object>,
    retired: bool,
}

impl HeapSlot {
    pub const EMPTY: Self = Self {
        generation: 1,
        color: Color::White,
        next_free: None,
        object: None,
        retired: false,
    };
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HeapError {
    OutOfMemory,
    CapacityTooLarge,
    InvalidRoot(ObjectId),
    InvalidChild(ObjectId),
    ScratchTooSmall,
    InvalidRootMetadata,
    CorruptHeap,
    CorruptFreeList,
}

/// A root declaration is evidence supplied by the caller, not an inferred
/// property of the heap. Missing metadata is never treated as an empty root
/// set.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RootState<'a> {
    Certified(&'a [ObjectId]),
    CertifiedEmpty,
    NotSafepoint,
    Invalid,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CollectStats {
    pub live: usize,
    pub reclaimed: usize,
}

/// A non-moving heap over caller-owned slots. No allocator, global state,
/// operating-system service, or standard-library facility is used.
pub struct Heap<'a> {
    slots: &'a mut [HeapSlot],
    high_water: usize,
    free_head: Option<u32>,
    live_count: usize,
}

impl<'a> Heap<'a> {
    pub fn new(slots: &'a mut [HeapSlot]) -> Result<Self, HeapError> {
        if slots.len() > u32::MAX as usize {
            return Err(HeapError::CapacityTooLarge);
        }
        for slot in slots.iter_mut() {
            *slot = HeapSlot::EMPTY;
        }
        Ok(Self {
            slots,
            high_water: 0,
            free_head: None,
            live_count: 0,
        })
    }

    pub const fn capacity(&self) -> usize {
        self.slots.len()
    }

    pub const fn live_count(&self) -> usize {
        self.live_count
    }

    pub const fn high_water(&self) -> usize {
        self.high_water
    }

    /// Allocate from the free-list first, then from the unused suffix.
    /// OOM is explicit and never wraps an index or overwrites a live object.
    pub fn allocate(&mut self, object: Object) -> Result<ObjectId, HeapError> {
        let index = if let Some(free) = self.free_head {
            let index = free as usize;
            if index >= self.high_water {
                return Err(HeapError::CorruptFreeList);
            }
            let slot = &self.slots[index];
            if slot.object.is_some() || slot.retired {
                return Err(HeapError::CorruptFreeList);
            }
            self.free_head = slot.next_free;
            index
        } else {
            if self.high_water >= self.slots.len() {
                return Err(HeapError::OutOfMemory);
            }
            let index = self.high_water;
            self.high_water += 1;
            index
        };

        let slot = &mut self.slots[index];
        if slot.object.is_some() || slot.retired || slot.generation == 0 {
            return Err(HeapError::CorruptHeap);
        }
        slot.color = Color::White;
        slot.next_free = None;
        slot.object = Some(object);
        self.live_count += 1;
        Ok(ObjectId {
            slot: index as u32,
            generation: slot.generation,
        })
    }

    /// Resolve a handle only when both its slot and generation are current.
    pub fn get(&self, id: ObjectId) -> Result<Object, HeapError> {
        let index = self.validate(id).map_err(|_| HeapError::InvalidRoot(id))?;
        self.slots[index].object.ok_or(HeapError::CorruptHeap)
    }

    /// Replace an object's fields. This is useful for mutable graph edges and
    /// makes cyclic-graph collection testable without raw pointers.
    pub fn write(&mut self, id: ObjectId, object: Object) -> Result<(), HeapError> {
        let index = self.validate(id).map_err(|_| HeapError::InvalidRoot(id))?;
        self.slots[index].object = Some(object);
        Ok(())
    }

    /// Try allocation, collect only at a certified safepoint on OOM, then
    /// retry exactly once. No safepoint metadata means deterministic OOM.
    pub fn allocate_with_gc(
        &mut self,
        object: Object,
        roots: RootState<'_>,
        scratch: &mut [Option<ObjectId>],
    ) -> Result<ObjectId, HeapError> {
        match self.allocate(object) {
            Ok(id) => return Ok(id),
            Err(HeapError::OutOfMemory) => {}
            Err(error) => return Err(error),
        }

        match roots {
            RootState::Certified(roots) => {
                self.collect(roots, scratch)?;
            }
            RootState::CertifiedEmpty => {
                self.collect(&[], scratch)?;
            }
            RootState::NotSafepoint => return Err(HeapError::OutOfMemory),
            RootState::Invalid => return Err(HeapError::InvalidRootMetadata),
        }

        self.allocate(object)
    }

    /// Iterative tri-colour mark/sweep. The worklist is fully caller-owned;
    /// each live object is enqueued at most once, so capacity N is sufficient
    /// for a heap with N slots.
    pub fn collect(
        &mut self,
        roots: &[ObjectId],
        scratch: &mut [Option<ObjectId>],
    ) -> Result<CollectStats, HeapError> {
        for slot in self.slots[..self.high_water].iter_mut() {
            if slot.object.is_some() {
                slot.color = Color::White;
            }
        }

        let mut work_len = 0usize;
        for root in roots.iter().copied() {
            let index = self.validate(root).map_err(|_| HeapError::InvalidRoot(root))?;
            if self.slots[index].color == Color::White {
                if work_len >= scratch.len() {
                    return Err(HeapError::ScratchTooSmall);
                }
                self.slots[index].color = Color::Gray;
                scratch[work_len] = Some(root);
                work_len += 1;
            }
        }

        while work_len != 0 {
            work_len -= 1;
            let id = scratch[work_len].take().ok_or(HeapError::CorruptHeap)?;
            let index = self.validate(id).map_err(|_| HeapError::InvalidChild(id))?;
            if self.slots[index].color != Color::Gray {
                return Err(HeapError::CorruptHeap);
            }
            let object = self.slots[index].object.ok_or(HeapError::CorruptHeap)?;

            match object {
                Object::Pair { car, cdr } => {
                    self.trace_edge(car, scratch, &mut work_len)?;
                    self.trace_edge(cdr, scratch, &mut work_len)?;
                }
            }

            self.slots[index].color = Color::Black;
        }

        // Validate the completed mark state before mutating any object. A
        // Gray slot here would mean the worklist failed to close the graph.
        for slot in self.slots[..self.high_water].iter() {
            if slot.object.is_some() && slot.color == Color::Gray {
                return Err(HeapError::CorruptHeap);
            }
        }

        let mut stats = CollectStats::default();
        for index in 0..self.high_water {
            let slot = &mut self.slots[index];
            if slot.object.is_none() {
                continue;
            }

            match slot.color {
                Color::Black => {
                    slot.color = Color::White;
                    stats.live += 1;
                }
                Color::White => {
                    slot.object = None;
                    slot.color = Color::White;
                    stats.reclaimed += 1;

                    if let Some(next_generation) = slot.generation.checked_add(1) {
                        slot.generation = next_generation;
                        slot.next_free = self.free_head;
                        self.free_head = Some(index as u32);
                    } else {
                        // Never wrap a generation: permanently retire this
                        // slot so an ancient handle can never become valid.
                        slot.retired = true;
                        slot.next_free = None;
                    }
                }
                Color::Gray => return Err(HeapError::CorruptHeap),
            }
        }

        self.live_count = stats.live;
        Ok(stats)
    }

    fn trace_edge(
        &mut self,
        edge: Edge,
        scratch: &mut [Option<ObjectId>],
        work_len: &mut usize,
    ) -> Result<(), HeapError> {
        let child = match edge {
            Edge::Immediate => return Ok(()),
            Edge::Reference(id) => id,
        };
        let index = self.validate(child).map_err(|_| HeapError::InvalidChild(child))?;
        if self.slots[index].color != Color::White {
            return Ok(());
        }
        if *work_len >= scratch.len() {
            return Err(HeapError::ScratchTooSmall);
        }
        self.slots[index].color = Color::Gray;
        scratch[*work_len] = Some(child);
        *work_len += 1;
        Ok(())
    }

    fn validate(&self, id: ObjectId) -> Result<usize, HeapError> {
        let index = id.slot as usize;
        if index >= self.high_water {
            return Err(HeapError::InvalidRoot(id));
        }
        let slot = self.slots.get(index).ok_or(HeapError::InvalidRoot(id))?;
        if slot.generation != id.generation || slot.object.is_none() {
            return Err(HeapError::InvalidRoot(id));
        }
        Ok(index)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pair(car: Edge, cdr: Edge) -> Object {
        Object::Pair { car, cdr }
    }

    #[test]
    fn reachable_graph_survives_and_unreachable_slot_is_reused() {
        let mut storage = [HeapSlot::EMPTY; 8];
        let mut heap = Heap::new(&mut storage).unwrap();
        let leaf = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let root = heap.allocate(pair(Edge::Reference(leaf), Edge::Immediate)).unwrap();
        let garbage = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let mut scratch = [None; 8];

        let stats = heap.collect(&[root], &mut scratch).unwrap();

        assert_eq!(stats, CollectStats { live: 2, reclaimed: 1 });
        assert_eq!(heap.live_count(), 2);
        assert!(heap.get(root).is_ok());
        assert!(heap.get(leaf).is_ok());
        assert_eq!(heap.get(garbage), Err(HeapError::InvalidRoot(garbage)));

        let replacement = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        assert_eq!(replacement.slot(), garbage.slot());
        assert_ne!(replacement.generation(), garbage.generation());
        assert_eq!(heap.get(garbage), Err(HeapError::InvalidRoot(garbage)));
    }

    #[test]
    fn rooted_cycle_survives_and_unrooted_cycle_is_reclaimed() {
        let mut storage = [HeapSlot::EMPTY; 4];
        let mut heap = Heap::new(&mut storage).unwrap();
        let left = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let right = heap.allocate(pair(Edge::Reference(left), Edge::Immediate)).unwrap();
        heap.write(left, pair(Edge::Immediate, Edge::Reference(right))).unwrap();
        let mut scratch = [None; 4];

        let rooted = heap.collect(&[left], &mut scratch).unwrap();
        assert_eq!(rooted, CollectStats { live: 2, reclaimed: 0 });
        assert!(heap.get(left).is_ok());
        assert!(heap.get(right).is_ok());

        let unrooted = heap.collect(&[], &mut scratch).unwrap();
        assert_eq!(unrooted, CollectStats { live: 0, reclaimed: 2 });
        assert_eq!(heap.live_count(), 0);
    }

    #[test]
    fn deep_chain_is_traced_iteratively() {
        const CAPACITY: usize = 1024;
        let mut storage = [HeapSlot::EMPTY; CAPACITY];
        let mut heap = Heap::new(&mut storage).unwrap();
        let mut root = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        for _ in 1..CAPACITY {
            root = heap
                .allocate(pair(Edge::Immediate, Edge::Reference(root)))
                .unwrap();
        }
        let mut scratch = [None; CAPACITY];

        let stats = heap.collect(&[root], &mut scratch).unwrap();

        assert_eq!(stats, CollectStats { live: CAPACITY, reclaimed: 0 });
        assert_eq!(heap.live_count(), CAPACITY);
    }

    #[test]
    fn allocation_collects_then_retries_once() {
        let mut storage = [HeapSlot::EMPTY; 3];
        let mut heap = Heap::new(&mut storage).unwrap();
        let root = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let garbage = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let _other_garbage = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let roots = [root];
        let mut scratch = [None; 3];

        let allocated = heap
            .allocate_with_gc(
                pair(Edge::Immediate, Edge::Immediate),
                RootState::Certified(&roots),
                &mut scratch,
            )
            .unwrap();

        assert_eq!(heap.live_count(), 2);
        assert!(heap.get(root).is_ok());
        assert!(heap.get(allocated).is_ok());
        assert_eq!(heap.get(garbage), Err(HeapError::InvalidRoot(garbage)));
    }

    #[test]
    fn no_safepoint_never_collects_and_preserves_deterministic_oom() {
        let mut storage = [HeapSlot::EMPTY; 2];
        let mut heap = Heap::new(&mut storage).unwrap();
        let _live = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let _garbage = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let mut scratch = [None; 2];

        let result = heap.allocate_with_gc(
            pair(Edge::Immediate, Edge::Immediate),
            RootState::NotSafepoint,
            &mut scratch,
        );

        assert_eq!(result, Err(HeapError::OutOfMemory));
        assert_eq!(heap.live_count(), 2);
    }

    #[test]
    fn all_live_objects_produce_oom_after_a_certified_collection() {
        let mut storage = [HeapSlot::EMPTY; 2];
        let mut heap = Heap::new(&mut storage).unwrap();
        let first = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let second = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let roots = [first, second];
        let mut scratch = [None; 2];

        let result = heap.allocate_with_gc(
            pair(Edge::Immediate, Edge::Immediate),
            RootState::Certified(&roots),
            &mut scratch,
        );

        assert_eq!(result, Err(HeapError::OutOfMemory));
        assert!(heap.get(first).is_ok());
        assert!(heap.get(second).is_ok());
        assert_eq!(heap.live_count(), 2);
    }

    #[test]
    fn invalid_child_fails_closed_without_sweeping_other_objects() {
        let mut storage = [HeapSlot::EMPTY; 4];
        let mut heap = Heap::new(&mut storage).unwrap();
        let old = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let mut scratch = [None; 4];
        heap.collect(&[], &mut scratch).unwrap();

        let new = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        assert_eq!(new.slot(), old.slot());
        assert_ne!(new.generation(), old.generation());
        let owner = heap.allocate(pair(Edge::Reference(old), Edge::Immediate)).unwrap();

        let result = heap.collect(&[owner], &mut scratch);

        assert_eq!(result, Err(HeapError::InvalidChild(old)));
        assert_eq!(heap.live_count(), 2);
        assert!(heap.get(new).is_ok());
        assert!(heap.get(owner).is_ok());
    }

    #[test]
    fn invalid_root_metadata_is_not_an_empty_root_set() {
        let mut storage = [HeapSlot::EMPTY; 1];
        let mut heap = Heap::new(&mut storage).unwrap();
        heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let mut scratch = [None; 1];

        let result = heap.allocate_with_gc(
            pair(Edge::Immediate, Edge::Immediate),
            RootState::Invalid,
            &mut scratch,
        );

        assert_eq!(result, Err(HeapError::InvalidRootMetadata));
        assert_eq!(heap.live_count(), 1);
    }

    #[test]
    fn undersized_worklist_fails_before_sweep() {
        let mut storage = [HeapSlot::EMPTY; 4];
        let mut heap = Heap::new(&mut storage).unwrap();
        let left = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let right = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        let root = heap
            .allocate(pair(Edge::Reference(left), Edge::Reference(right)))
            .unwrap();
        let mut too_small = [None; 1];

        assert_eq!(heap.collect(&[root], &mut too_small), Err(HeapError::ScratchTooSmall));
        assert_eq!(heap.live_count(), 3);
        assert!(heap.get(left).is_ok());
        assert!(heap.get(right).is_ok());
        assert!(heap.get(root).is_ok());
    }

    #[test]
    fn generation_exhaustion_retires_instead_of_wrapping() {
        let mut storage = [HeapSlot::EMPTY; 1];
        let mut heap = Heap::new(&mut storage).unwrap();
        let first = heap.allocate(pair(Edge::Immediate, Edge::Immediate)).unwrap();
        heap.slots[first.slot as usize].generation = u32::MAX;
        let max_generation = ObjectId {
            slot: first.slot,
            generation: u32::MAX,
        };
        let mut scratch = [None; 1];

        assert_eq!(heap.collect(&[], &mut scratch).unwrap().reclaimed, 1);
        assert!(heap.slots[first.slot as usize].retired);
        assert_eq!(heap.allocate(pair(Edge::Immediate, Edge::Immediate)), Err(HeapError::OutOfMemory));
        assert_eq!(heap.get(max_generation), Err(HeapError::InvalidRoot(max_generation)));
    }
}
