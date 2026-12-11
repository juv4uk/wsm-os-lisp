//! View tree and pointer-event routing — a clean-room mechanism.
//!
//! # What this is
//!
//! An arena of views. Each view owns a frame (a rectangle) and links to its
//! parent, its first child and its next sibling. Order among siblings is
//! draw order: **later siblings are drawn on top**.
//!
//! This is the view hierarchy the Lisa Toolkit and MacApp lineage used,
//! reconstructed from the published rules rather than copied. No source code
//! from any historical repository is reproduced here; the historical trees are
//! all-rights-reserved or GPL. See `docs/regions-cleanroom.md`.
//!
//! # The three rules
//!
//! 1. **A click travels top-down.** Among the views under the pointer, the
//!    last-drawn one wins, because it is the one the user sees.
//! 2. **An unhandled click bubbles up.** A view that ignores a click lets its
//!    parent see it. This is why a window's title bar can drag the window even
//!    though the click started inside the window's content area.
//! 3. **A view never paints under a later sibling.** [`ViewTree::visible_region`]
//!    returns the part of a view that no view drawn above it covers.
//!
//! # Why an arena and not pointers
//!
//! `no_std`, allocation-free, like the rest of this crate. Views are addressed
//! by index, so there is no aliasing question and no lifetime to thread
//! through. A stale index is caught by [`ViewTree::get`] returning `None`
//! instead of touching freed memory.

use crate::regions::{Rect, Region, RegionError};

/// Maximum views in one tree.
pub const MAX_VIEWS: usize = 32;

/// Index of a view inside a [`ViewTree`].
#[derive(Clone, Copy, PartialEq, Eq, Debug, PartialOrd, Ord)]
pub struct ViewId(pub u16);

/// How a view answers a click.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum ClickResult {
    /// The view consumed the click; the search stops here.
    Handled,
    /// The view ignored the click; it should go to the parent.
    Ignored,
}

/// One node of the tree.
#[derive(Clone, Copy, Debug)]
struct View {
    frame: Rect,
    parent: Option<ViewId>,
    first_child: Option<ViewId>,
    next_sibling: Option<ViewId>,
    /// Views that accept clicks. A view with `false` is transparent to input
    /// but still drawn — useful for decorations.
    accepts_click: bool,
}

impl Default for View {
    fn default() -> Self {
        Self {
            frame: Rect::default(),
            parent: None,
            first_child: None,
            next_sibling: None,
            accepts_click: false,
        }
    }
}

/// Why an operation could not be completed.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum TreeError {
    /// No room for another view.
    Full,
    /// The parent index does not name a live view.
    NoSuchParent,
    /// The view index does not name a live view.
    NoSuchView,
}

/// An arena of views plus their tree links.
#[derive(Clone, Copy, Debug)]
pub struct ViewTree {
    views: [View; MAX_VIEWS],
    live: [bool; MAX_VIEWS],
    len: usize,
    root: Option<ViewId>,
}

impl Default for ViewTree {
    fn default() -> Self {
        Self {
            views: [View::default(); MAX_VIEWS],
            live: [false; MAX_VIEWS],
            len: 0,
            root: None,
        }
    }
}

impl ViewTree {
    pub fn new() -> Self {
        Self::default()
    }

    /// Number of views ever added.
    pub fn len(&self) -> usize {
        self.len
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    pub fn root(&self) -> Option<ViewId> {
        self.root
    }

    /// Borrow a view, or `None` if the index is stale.
    pub fn get(&self, id: ViewId) -> Option<&Rect> {
        let index = id.0 as usize;
        if index < MAX_VIEWS && self.live[index] {
            Some(&self.views[index].frame)
        } else {
            None
        }
    }

    pub fn parent(&self, id: ViewId) -> Option<ViewId> {
        let index = id.0 as usize;
        if index < MAX_VIEWS && self.live[index] {
            self.views[index].parent
        } else {
            None
        }
    }

    /// Adds a child. The first added child is drawn first, so later children
    /// appear on top of it.
    pub fn add_child(
        &mut self,
        parent: Option<ViewId>,
        frame: Rect,
        accepts_click: bool,
    ) -> Result<ViewId, TreeError> {
        if self.len == MAX_VIEWS {
            return Err(TreeError::Full);
        }
        if let Some(parent_id) = parent {
            let parent_index = parent_id.0 as usize;
            if parent_index >= MAX_VIEWS || !self.live[parent_index] {
                return Err(TreeError::NoSuchParent);
            }
        }

        let index = self.len;
        let id = ViewId(index as u16);
        self.views[index] = View {
            frame,
            parent,
            first_child: None,
            next_sibling: None,
            accepts_click,
        };
        self.live[index] = true;
        self.len += 1;

        match parent {
            None => {
                if self.root.is_none() {
                    self.root = Some(id);
                }
            }
            Some(parent_id) => {
                let parent_index = parent_id.0 as usize;
                // Append as the last child so it is drawn last, i.e. on top.
                match self.views[parent_index].first_child {
                    None => self.views[parent_index].first_child = Some(id),
                    Some(mut current) => {
                        while let Some(next) = self.views[current.0 as usize].next_sibling {
                            current = next;
                        }
                        self.views[current.0 as usize].next_sibling = Some(id);
                    }
                }
            }
        }

        Ok(id)
    }

    /// Moves a view's frame. The caller decides what to repaint.
    pub fn move_to(&mut self, id: ViewId, frame: Rect) -> Result<(), TreeError> {
        let index = id.0 as usize;
        if index >= MAX_VIEWS || !self.live[index] {
            return Err(TreeError::NoSuchView);
        }
        self.views[index].frame = frame;
        Ok(())
    }

    /// The topmost view under the point, ignoring views that refuse clicks.
    ///
    /// Children are visited last-first so the later sibling — the one drawn on
    /// top — wins. The search descends, so a child beats its own parent.
    pub fn hit_test(&self, x: i16, y: i16) -> Option<ViewId> {
        self.hit_in(self.root, x, y)
    }

    fn hit_in(&self, view: Option<ViewId>, x: i16, y: i16) -> Option<ViewId> {
        let id = view?;
        let node = &self.views[id.0 as usize];
        if !node.frame.contains_point(x, y) {
            return None;
        }

        // Depth first, last sibling first.
        let mut children: [Option<ViewId>; MAX_VIEWS] = [None; MAX_VIEWS];
        let mut count = 0;
        let mut current = node.first_child;
        while let Some(child) = current {
            if count < MAX_VIEWS {
                children[count] = Some(child);
                count += 1;
            }
            current = self.views[child.0 as usize].next_sibling;
        }
        for slot in children[..count].iter().rev() {
            if let Some(found) = self.hit_in(*slot, x, y) {
                return Some(found);
            }
        }

        if node.accepts_click {
            Some(id)
        } else {
            None
        }
    }

    /// Routes a click: the hit view first, then its parents until one handles
    /// it. Returns the view that handled the click, or `None` if nothing did.
    ///
    /// `handles` is called with each candidate in turn; the first `Handled`
    /// stops the walk.
    pub fn route_click<F>(&self, x: i16, y: i16, mut handles: F) -> Option<ViewId>
    where
        F: FnMut(ViewId) -> ClickResult,
    {
        let mut candidate = self.hit_test(x, y);
        while let Some(id) = candidate {
            if handles(id) == ClickResult::Handled {
                return Some(id);
            }
            candidate = self.parent(id);
        }
        None
    }

    /// The part of `id` that no view drawn above it covers.
    ///
    /// Walks the ancestor chain. At every level, every later sibling is drawn
    /// on top, so each one is subtracted.
    pub fn visible_region(&self, id: ViewId) -> Result<Region, RegionError> {
        let index = id.0 as usize;
        if index >= MAX_VIEWS || !self.live[index] {
            return Ok(Region::empty());
        }

        let mut region = Region::from_rect(self.views[index].frame);
        let mut current = id;

        loop {
            let node = &self.views[current.0 as usize];
            let mut sibling = node.next_sibling;
            while let Some(other) = sibling {
                region = region.subtract(&Region::from_rect(self.views[other.0 as usize].frame))?;
                sibling = self.views[other.0 as usize].next_sibling;
            }
            match node.parent {
                Some(parent) => current = parent,
                None => break,
            }
        }

        Ok(region)
    }
}

impl Rect {
    /// Half-open containment: `x0 <= x < x1`.
    pub fn contains_point(&self, x: i16, y: i16) -> bool {
        x >= self.x0 && x < self.x1 && y >= self.y0 && y < self.y1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rect(x0: i16, y0: i16, x1: i16, y1: i16) -> Rect {
        Rect::new(x0, y0, x1, y1)
    }

    fn two_windows() -> (ViewTree, ViewId, ViewId) {
        let mut tree = ViewTree::new();
        let desktop = tree.add_child(None, rect(0, 0, 80, 24), false).unwrap();
        let lower = tree.add_child(Some(desktop), rect(2, 2, 18, 7), true).unwrap();
        let upper = tree.add_child(Some(desktop), rect(8, 0, 20, 4), true).unwrap();
        (tree, lower, upper)
    }

    #[test]
    fn a_stale_index_is_not_dereferenced() {
        let tree = ViewTree::new();
        assert!(tree.get(ViewId(0)).is_none());
        assert!(tree.get(ViewId(999)).is_none());
    }

    #[test]
    fn a_full_tree_refuses_more_views() {
        let mut tree = ViewTree::new();
        let root = tree.add_child(None, rect(0, 0, 10, 10), false).unwrap();
        for _ in 1..MAX_VIEWS {
            tree.add_child(Some(root), rect(0, 0, 1, 1), false).unwrap();
        }
        assert_eq!(
            tree.add_child(Some(root), rect(0, 0, 1, 1), false),
            Err(TreeError::Full)
        );
    }

    #[test]
    fn a_child_beats_its_parent() {
        let (tree, lower, _) = two_windows();
        // (3,3) is inside both the desktop and the lower window.
        assert_eq!(tree.hit_test(3, 3), Some(lower));
    }

    #[test]
    fn the_later_sibling_wins_where_they_overlap() {
        let (tree, lower, upper) = two_windows();
        // (10,3) is inside both windows; the upper one is drawn later.
        assert_eq!(tree.hit_test(10, 3), Some(upper));
        // (3,5) is only inside the lower one.
        assert_eq!(tree.hit_test(3, 5), Some(lower));
    }

    #[test]
    fn a_view_that_refuses_clicks_is_transparent() {
        let mut tree = ViewTree::new();
        let root = tree.add_child(None, rect(0, 0, 80, 24), true).unwrap();
        tree.add_child(Some(root), rect(2, 2, 8, 8), false).unwrap();
        // The decoration covers the point but does not take the click.
        assert_eq!(tree.hit_test(4, 4), Some(root));
    }

    #[test]
    fn an_unhandled_click_bubbles_to_the_parent() {
        let (tree, lower, _) = two_windows();
        let mut seen = [None, None];
        let mut count = 0;
        let handled = tree.route_click(3, 3, |id| {
            seen[count] = Some(id);
            count += 1;
            ClickResult::Ignored
        });
        assert_eq!(handled, None, "nobody handled it");
        assert_eq!(seen[0], Some(lower), "the click starts at the hit view");
        assert_ne!(seen[1], Some(lower), "then moves to the parent");
    }

    #[test]
    fn the_first_view_that_handles_stops_the_walk() {
        let (tree, lower, _) = two_windows();
        let mut visits = 0;
        let handled = tree.route_click(3, 3, |_| {
            visits += 1;
            ClickResult::Handled
        });
        assert_eq!(handled, Some(lower));
        assert_eq!(visits, 1, "the walk stops at the first handler");
    }

    /// The property the window system rests on: a view's visible part is
    /// exactly its frame minus everything drawn above it.
    #[test]
    fn the_visible_region_excludes_later_siblings() {
        let (tree, lower, upper) = two_windows();
        let visible = tree.visible_region(lower).unwrap();

        assert_eq!(tree.get(upper).unwrap().area(), 48);
        assert_eq!(visible.area(), 80 - 20, "the overlap is 4x5 = 20 pixels");

        let upper_frame = *tree.get(upper).unwrap();
        let lower_frame = *tree.get(lower).unwrap();
        for y in 0..10i16 {
            for x in 0..24i16 {
                if upper_frame.contains_point(x, y) && lower_frame.contains_point(x, y) {
                    assert!(
                        !visible.contains(x, y),
                        "({x},{y}) is covered by the upper window but still visible"
                    );
                }
            }
        }
    }

    #[test]
    fn the_topmost_view_is_never_covered() {
        let (tree, _, upper) = two_windows();
        let visible = tree.visible_region(upper).unwrap();
        assert_eq!(visible.area(), tree.get(upper).unwrap().area());
    }

    #[test]
    fn moving_a_view_changes_what_is_visible_underneath() {
        let (mut tree, lower, upper) = two_windows();
        let before = tree.visible_region(lower).unwrap().area();
        // Drag the upper window away.
        tree.move_to(upper, rect(40, 10, 52, 14)).unwrap();
        let after = tree.visible_region(lower).unwrap().area();
        assert_eq!(before, 60);
        assert_eq!(after, 80, "nothing covers the lower window any more");
    }
}
