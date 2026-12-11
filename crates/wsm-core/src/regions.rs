//! Region algebra for window occlusion — a clean-room mechanism.
//!
//! # What this is
//!
//! A region is a bounding box plus horizontal bands. Each band carries an even
//! number of x-coordinates that toggle "inside / outside". Even count means
//! every band is closed.
//!
//! This is the representation the Lisa / QuickDraw lineage used, reconstructed
//! from the published structure (`rgnSize`, `rgnBBox`, then band data) rather
//! than copied: **no source code from any historical repository is reproduced
//! here.** The historical code is all-rights-reserved or GPL; this module is
//! written from the specification in `docs/regions-cleanroom.md`.
//!
//! # Why bands and not a rectangle list
//!
//! Subtracting one region from another is a linear walk over shared bands.
//! With a rectangle list it would be O(n*m) rectangle intersections. On the
//! hardware this design came from, that difference decided whether a window
//! could be dragged smoothly.
//!
//! # Why it lives in `wsm-core`
//!
//! Region algebra is a pure function over integers. It needs no allocator, no
//! clock, no filesystem and no bootloader, so it can be proven by unit tests
//! long before anything is booted. That is deliberate: the window system's
//! hardest correctness property — "a window never paints under another
//! window" — becomes checkable today.
//!
//! # Bounds
//!
//! `no_std` and allocation-free, like the rest of this crate. Capacity is a
//! mechanism bound, not a semantic limit: a region that would exceed it is
//! reported as [`RegionError::Overflow`] rather than silently truncated.

/// Maximum bands in one region.
pub const MAX_BANDS: usize = 32;
/// Maximum x-coordinate pairs (so `2 * MAX_PAIRS` numbers) in one band.
pub const MAX_PAIRS: usize = 16;

/// A half-open rectangle: `x0 <= x < x1`, `y0 <= y < y1`.
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Rect {
    pub x0: i16,
    pub y0: i16,
    pub x1: i16,
    pub y1: i16,
}

impl Rect {
    pub const fn new(x0: i16, y0: i16, x1: i16, y1: i16) -> Self {
        Self { x0, y0, x1, y1 }
    }

    pub const fn is_empty(&self) -> bool {
        self.x1 <= self.x0 || self.y1 <= self.y0
    }

    pub const fn area(&self) -> i32 {
        if self.is_empty() {
            0
        } else {
            (self.x1 - self.x0) as i32 * (self.y1 - self.y0) as i32
        }
    }

    pub const fn intersects(&self, other: &Rect) -> bool {
        self.x0 < other.x1 && other.x0 < self.x1 && self.y0 < other.y1 && other.y0 < self.y1
    }
}

/// One horizontal band: rows `y0..y1`, with x toggles.
#[derive(Clone, Copy, Debug)]
pub struct Band {
    pub y0: i16,
    pub y1: i16,
    xs: [i16; MAX_PAIRS * 2],
    n: usize,
}

impl Default for Band {
    fn default() -> Self {
        Self {
            y0: 0,
            y1: 0,
            xs: [0; MAX_PAIRS * 2],
            n: 0,
        }
    }
}

impl Band {
    /// Number of x values (always even).
    pub fn len(&self) -> usize {
        self.n
    }

    pub fn is_empty(&self) -> bool {
        self.n == 0
    }

    /// The x toggles as a slice.
    pub fn xs(&self) -> &[i16] {
        &self.xs[..self.n]
    }

    fn push_pair(&mut self, a: i16, b: i16) -> Result<(), RegionError> {
        if self.n + 2 > self.xs.len() {
            return Err(RegionError::Overflow);
        }
        self.xs[self.n] = a;
        self.xs[self.n + 1] = b;
        self.n += 2;
        Ok(())
    }
}

/// Why a region operation could not be completed.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum RegionError {
    /// The result needs more bands or more x pairs than the fixed capacity.
    Overflow,
}

/// A region: bounding box plus bands.
#[derive(Clone, Copy, Debug)]
pub struct Region {
    bbox: Rect,
    bands: [Band; MAX_BANDS],
    len: usize,
}

impl Default for Region {
    fn default() -> Self {
        Self {
            bbox: Rect::default(),
            bands: [Band::default(); MAX_BANDS],
            len: 0,
        }
    }
}

impl Region {
    /// An empty region.
    pub fn empty() -> Self {
        Self::default()
    }

    /// A rectangular region.
    pub fn from_rect(rect: Rect) -> Self {
        let mut region = Self::default();
        if rect.is_empty() {
            return region;
        }
        region.bbox = rect;
        let mut band = Band {
            y0: rect.y0,
            y1: rect.y1,
            ..Band::default()
        };
        // Capacity is 2*MAX_PAIRS, so this cannot fail for a rectangle.
        let _ = band.push_pair(rect.x0, rect.x1);
        region.bands[0] = band;
        region.len = 1;
        region
    }

    pub fn bbox(&self) -> Rect {
        self.bbox
    }

    pub fn bands(&self) -> &[Band] {
        &self.bands[..self.len]
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    /// Total covered area in pixels.
    pub fn area(&self) -> i32 {
        let mut total = 0;
        for band in self.bands() {
            let xs = band.xs();
            let mut i = 0;
            while i + 1 < xs.len() {
                total += (xs[i + 1] - xs[i]) as i32 * (band.y1 - band.y0) as i32;
                i += 2;
            }
        }
        total
    }

    /// True if the point is inside.
    pub fn contains(&self, x: i16, y: i16) -> bool {
        if x < self.bbox.x0 || x >= self.bbox.x1 || y < self.bbox.y0 || y >= self.bbox.y1 {
            return false;
        }
        for band in self.bands() {
            if y < band.y0 || y >= band.y1 {
                continue;
            }
            let xs = band.xs();
            let mut inside = false;
            let mut i = 0;
            while i < xs.len() {
                if x >= xs[i] {
                    inside = !inside;
                }
                i += 1;
            }
            return inside;
        }
        false
    }

    /// `self - other`. The visible part of a lower window once an upper one
    /// covers it.
    pub fn subtract(&self, other: &Region) -> Result<Region, RegionError> {
        if !self.bbox.intersects(&other.bbox) {
            return Ok(*self);
        }
        let mut out = Region::default();
        let mut bbox = Rect {
            x0: i16::MAX,
            y0: i16::MAX,
            x1: i16::MIN,
            y1: i16::MIN,
        };
        let mut any = false;

        for band in self.bands() {
            let mut pieces = Region::default();
            pieces.push_band(*band)?;

            for cut in other.bands() {
                let mut next = Region::default();
                for piece in pieces.bands() {
                    subtract_band(piece, cut, &mut next)?;
                }
                pieces = next;
                if pieces.is_empty() {
                    break;
                }
            }

            for piece in pieces.bands() {
                out.push_band(*piece)?;
                any = true;
                bbox.x0 = bbox.x0.min(piece.xs()[0]);
                bbox.y0 = bbox.y0.min(piece.y0);
                bbox.x1 = bbox.x1.max(piece.xs()[piece.len() - 1]);
                bbox.y1 = bbox.y1.max(piece.y1);
            }
        }

        if !any {
            return Ok(Region::empty());
        }
        out.bbox = bbox;
        out.merge_adjacent();
        Ok(out)
    }

    fn push_band(&mut self, band: Band) -> Result<(), RegionError> {
        if band.is_empty() {
            return Ok(());
        }
        if self.len == MAX_BANDS {
            return Err(RegionError::Overflow);
        }
        self.bands[self.len] = band;
        self.len += 1;
        Ok(())
    }

    /// Joins vertically adjacent bands that carry identical x toggles, so the
    /// band count stays proportional to real shape complexity.
    fn merge_adjacent(&mut self) {
        let mut write = 0;
        for read in 0..self.len {
            if write > 0 {
                let previous = self.bands[write - 1];
                let current = self.bands[read];
                if previous.y1 == current.y0 && previous.xs() == current.xs() {
                    self.bands[write - 1].y1 = current.y1;
                    continue;
                }
            }
            self.bands[write] = self.bands[read];
            write += 1;
        }
        self.len = write;
    }
}

/// Removes `cut` from `piece`, appending the remainder to `out`.
fn subtract_band(piece: &Band, cut: &Band, out: &mut Region) -> Result<(), RegionError> {
    let y0 = piece.y0.max(cut.y0);
    let y1 = piece.y1.min(cut.y1);
    if y0 >= y1 {
        // No vertical overlap: the whole piece survives.
        return out.push_band(*piece);
    }

    // Above the cut.
    if piece.y0 < y0 {
        out.push_band(Band {
            y0: piece.y0,
            y1: y0,
            ..*piece
        })?;
    }
    // Below the cut.
    if y1 < piece.y1 {
        out.push_band(Band {
            y0: y1,
            y1: piece.y1,
            ..*piece
        })?;
    }

    // Between: subtract the cut's x intervals from ours.
    let mut remaining = Band {
        y0,
        y1,
        ..Band::default()
    };
    let piece_xs = piece.xs();
    let cut_xs = cut.xs();

    let mut i = 0;
    while i + 1 < piece_xs.len() {
        let (mut start, end) = (piece_xs[i], piece_xs[i + 1]);
        let mut j = 0;
        while j + 1 < cut_xs.len() {
            let (cut_start, cut_end) = (cut_xs[j], cut_xs[j + 1]);
            if cut_end <= start || cut_start >= end {
                j += 2;
                continue;
            }
            if cut_start > start {
                remaining.push_pair(start, cut_start.min(end))?;
            }
            start = start.max(cut_end);
            if start >= end {
                break;
            }
            j += 2;
        }
        if start < end {
            remaining.push_pair(start, end)?;
        }
        i += 2;
    }

    out.push_band(remaining)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rect(x0: i16, y0: i16, x1: i16, y1: i16) -> Region {
        Region::from_rect(Rect::new(x0, y0, x1, y1))
    }

    #[test]
    fn a_rectangle_reports_its_area() {
        assert_eq!(rect(2, 2, 18, 7).area(), 16 * 5);
    }

    #[test]
    fn an_empty_rectangular_region_has_no_area() {
        assert_eq!(rect(5, 5, 5, 9).area(), 0);
        assert!(rect(5, 5, 5, 9).is_empty());
    }

    #[test]
    fn subtracting_a_disjoint_region_changes_nothing() {
        let a = rect(2, 2, 18, 7);
        let b = rect(40, 40, 50, 50);
        assert_eq!(a.subtract(&b).unwrap().area(), a.area());
    }

    #[test]
    fn a_fully_covering_region_leaves_nothing() {
        let a = rect(2, 2, 18, 7);
        let b = rect(0, 0, 30, 30);
        assert_eq!(a.subtract(&b).unwrap().area(), 0);
    }

    /// The property the whole window system rests on: what remains visible of
    /// a lower window never overlaps the upper one.
    #[test]
    fn the_visible_part_never_overlaps_the_cover() {
        let lower = rect(2, 2, 18, 7);
        let upper = rect(8, 0, 20, 4);
        let visible = lower.subtract(&upper).unwrap();

        assert_eq!(visible.area(), 60, "80 - 20 = 60 visible pixels");

        for y in -2..12i16 {
            for x in -2..24i16 {
                if upper.contains(x, y) {
                    assert!(
                        !visible.contains(x, y),
                        "({x},{y}) is covered by the upper window but still marked visible"
                    );
                }
            }
        }
    }

    #[test]
    fn subtracting_twice_is_idempotent() {
        let lower = rect(2, 2, 18, 7);
        let upper = rect(8, 0, 20, 4);
        let once = lower.subtract(&upper).unwrap();
        let twice = once.subtract(&upper).unwrap();
        assert_eq!(once.area(), twice.area());
    }

    #[test]
    fn two_covers_stack_correctly() {
        let lower = rect(0, 0, 20, 10);
        let first = rect(2, 2, 8, 8);
        let second = rect(12, 2, 18, 8);

        let visible = lower.subtract(&first).unwrap().subtract(&second).unwrap();
        assert_eq!(visible.area(), 200 - 36 - 36);
    }

    #[test]
    fn contains_matches_the_rectangle_for_a_plain_region() {
        let a = rect(3, 4, 9, 11);
        assert!(a.contains(3, 4));
        assert!(a.contains(8, 10));
        assert!(!a.contains(9, 10));
        assert!(!a.contains(3, 11));
        assert!(!a.contains(2, 4));
    }

    #[test]
    fn adjacent_bands_merge_so_complexity_stays_low() {
        let lower = rect(0, 0, 10, 10);
        let cut = rect(4, 2, 6, 8);
        let visible = lower.subtract(&cut).unwrap();
        // A notch in the middle leaves three bands: above, beside, below.
        assert_eq!(visible.bands().len(), 3);
    }
}
