use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex, PoisonError},
    time::SystemTime,
};

use wgpu::util::DeviceExt as _;
use yfcm_core::{Params, Recipe, Table, colour, parts::DateStamp, read_cube};

use crate::{
    deep::{Deep, Map},
    draw::Sheet,
    edit::{CURVE, Edited, Grey, edited},
    extras::{Needs, extras},
    gpu::{Gpu, LIGHT, Pass, extra_buffer},
    join::Under,
    plan::dice,
};

/// A camera ready to use: its numbers and its colours on the graphics card, and what the recipe adds to them.
#[derive(Clone)]
pub struct Look {
    pub(crate) p: Params,
    pub(crate) strength: f32,
    pub(crate) table: wgpu::TextureView,
    pub(crate) table_size: u32,
    pub(crate) extra: wgpu::Buffer,
    pub(crate) needs: Needs,
    pub(crate) stretch: f32,
    pub(crate) stamp: Option<Arc<DateStamp>>,
    pub(crate) sheet: Option<Arc<Sheet>>,
    pub(crate) edit: Option<Arc<Edited>>,
    /// Lines for the colours of the print.
    pub(crate) curves: Option<wgpu::TextureView>,
    /// Exposures that lie under this one.
    pub(crate) under: Option<Under>,
    /// What is done with depth.
    pub(crate) deep: Option<Arc<Deep>>,
}

/// A table out of a file. The last one is kept, because a slider asks for it again and again.
fn table_of(path: &Path) -> Option<Arc<Table>> {
    type Kept = Option<(PathBuf, SystemTime, Arc<Table>)>;
    static LAST: Mutex<Kept> = Mutex::new(None);
    let when = std::fs::metadata(path).ok()?.modified().ok()?;
    let mut last = LAST.lock().unwrap_or_else(PoisonError::into_inner);
    if let Some((.., t)) = last.as_ref().filter(|(p, w, _)| p == path && *w == when) {
        return Some(t.clone());
    }
    let table = Arc::new(read_cube(&String::from_utf8_lossy(&std::fs::read(path).ok()?)).ok()?.1);
    *last = Some((path.to_owned(), when, table.clone()));
    Some(table)
}

/// What is done with depth, with the picture that the recipe names. The last few are kept as they are, so that a slider of
/// another tool does not make the blur anew.
fn deep_of(gpu: &Gpu, d: Arc<Deep>, home: &Path) -> Arc<Deep> {
    type Kept = Vec<(usize, PathBuf, SystemTime, Arc<Deep>)>;
    static LAST: Mutex<Kept> = Mutex::new(Vec::new());
    let Some(path) = d.part.file.as_ref().map(|f| home.join(f)) else { return d };
    let Some(when) = std::fs::metadata(&path).ok().and_then(|m| m.modified().ok()) else { return d };
    let mut last = LAST.lock().unwrap_or_else(PoisonError::into_inner);
    let card = std::ptr::from_ref(gpu) as usize;
    let same = |k: &&(usize, PathBuf, SystemTime, Arc<Deep>)| k.0 == card && k.1 == path && k.2 == when;
    if let Some((.., old)) = last.iter().filter(same).find(|k| k.3.part == d.part) {
        return old.clone();
    }
    let known = last.iter().find(same).and_then(|k| k.3.map.clone());
    let Some(map) = known.or_else(|| Some(Map::new(gpu, Grey::read(&path)?, false))) else { return d };
    let now = Arc::new(Deep { part: d.part.clone(), map: Some(map) });
    if last.len() > 3 {
        last.remove(0);
    }
    last.push((card, path, when, now.clone()));
    now
}

fn line_texture(gpu: &Arc<Gpu>, cells: &[[f32; 4]]) -> wgpu::TextureView {
    let cells: Vec<[half::f16; 4]> = cells.iter().map(|c| c.map(half::f16::from_f32)).collect();
    let t = gpu.device.create_texture_with_data(
        &gpu.queue,
        &wgpu::TextureDescriptor {
            label: Some("curves"),
            size: wgpu::Extent3d { width: cells.len() as u32, height: 1, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: LIGHT,
            usage: wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
            texture_binding_view_dimension: None,
        },
        wgpu::util::TextureDataOrder::LayerMajor,
        bytemuck::cast_slice(&cells),
    );
    t.create_view(&Default::default())
}

impl Look {
    pub fn of(gpu: &Arc<Gpu>, recipe: &Recipe) -> Self {
        Self::made(gpu, recipe, None)
    }

    /// The same with all files that the recipe names, inside of `home`: a colour table, places that were found, depth.
    pub fn at_home(gpu: &Arc<Gpu>, recipe: &Recipe, home: &Path) -> Self {
        let mut look = Self::made(gpu, recipe, recipe.table.as_ref().and_then(|t| table_of(&home.join(t))));
        if let Some(e) = look.edit.take() {
            let mut e = Arc::unwrap_or_clone(e);
            e.load(home);
            look.edit = Some(Arc::new(e));
        }
        if let Some(d) = look.deep.take() {
            look.deep = Some(deep_of(gpu, d, home));
        }
        look
    }

    fn made(gpu: &Arc<Gpu>, recipe: &Recipe, table: Option<Arc<Table>>) -> Self {
        let worn = |p: &Params| recipe.texture.as_ref().map_or_else(|| p.clone(), |t| t.on(p));
        let own = worn(&recipe.p);
        let first = |c| match (&table, &recipe.look) {
            (Some(table), _) => table.at(c),
            (None, Some(look)) => look.at(c),
            (None, None) => colour::look(c, &own),
        };
        // Two cameras on one picture cost no more than one: their colours become one table, their numbers one set.
        let second = recipe.second.as_ref().filter(|s| s.mix > 0.0).map(|s| (s, worn(&s.p)));
        let camera = |c: colour::Rgb| {
            let a = first(c);
            let Some((s, p)) = &second else { return a };
            let a = [0, 1, 2].map(|i| c[i] + (a[i] - c[i]) * recipe.strength);
            let b = s.look.as_ref().map_or_else(|| colour::look(c, p), |l| l.at(c));
            [0, 1, 2].map(|i| {
                let b = c[i] + (b[i] - c[i]) * s.strength.clamp(0.0, 1.0);
                a[i] + (b - a[i]) * s.mix.min(1.0)
            })
        };
        let p = second.as_ref().map_or_else(|| own.clone(), |(s, p)| own.between(p, s.mix.min(1.0)));
        let strength = if second.is_some() { 1.0 } else { recipe.strength };
        // A table of a file keeps its own steps, or it would lose some.
        let steps = table.as_ref().map_or(33, |t| t.size().clamp(33, 65));
        let tilt = recipe.glass.as_ref().and_then(|g| g.tilt);
        let still = dice(recipe.seed, u32::MAX - 1);
        let tone = recipe.texture.clone().unwrap_or_default().tone(tilt, [still[0], still[1]]);
        let mut look = match tone {
            None => Self::with(gpu, &p, &Table::of(steps, camera), strength),
            // Age and paper stay when the camera's own look is turned down.
            Some(tone) => {
                let s = strength;
                let mixed = |c: colour::Rgb| {
                    let to = camera(c);
                    tone([0, 1, 2].map(|i| c[i] + (to[i] - c[i]) * s))
                };
                Self::with(gpu, &p, &Table::of(steps, mixed), 1.0)
            }
        };
        let (numbers, needs) = extras(recipe);
        if needs.any() {
            look.extra = extra_buffer(&gpu.device, &numbers);
        }
        look.needs = needs;
        look.stretch = recipe.glass.as_ref().map_or(1.0, |g| g.stretch());
        look.stamp = recipe.stamp.clone().filter(|s| s.date.is_some() || s.line.is_some()).map(Arc::new);
        look.sheet = Sheet::of(recipe).map(Arc::new);
        let mut passes = needs.passes();
        if look.stamp.is_some() || look.sheet.is_some() {
            passes.push(Pass::Worn);
        }
        look.edit = edited(recipe.edit.as_ref());
        if let Some(e) = &look.edit {
            passes.extend(e.needs.passes());
            if e.needs.print && !e.edit.curves.is_flat() {
                look.curves = Some(line_texture(gpu, &e.edit.curves.table(CURVE)));
            }
        }
        look.deep = recipe.depth.as_ref().filter(|d| d.does()).map(|d| Arc::new(Deep { part: d.clone(), map: None }));
        // A driver that refuses a pass says so again when it is used.
        let _ = gpu.warm(&passes);
        look
    }

    /// Puts the next exposure on others.
    pub fn with_under(mut self, gpu: &Gpu, under: Option<Under>) -> Self {
        if under.is_some() {
            let _ = gpu.warm(&[Pass::Under]);
        }
        self.under = under;
        self
    }

    /// By how much the picture has to be stretched along its long side, for a real front lens that pressed it together.
    pub fn stretch(&self) -> f32 {
        self.stretch
    }

    /// The colours of `table` with everything else of `p`.
    pub fn with(gpu: &Arc<Gpu>, p: &Params, table: &Table, strength: f32) -> Self {
        let cells: Vec<[half::f16; 4]> =
            table.cells().iter().map(|c| [c[0], c[1], c[2], 1.0].map(half::f16::from_f32)).collect();
        let side = table.size() as u32;
        let texture = gpu.device.create_texture_with_data(
            &gpu.queue,
            &wgpu::TextureDescriptor {
                label: Some("colours"),
                size: wgpu::Extent3d { width: side, height: side, depth_or_array_layers: side },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D3,
                format: LIGHT,
                usage: wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
                texture_binding_view_dimension: None,
            },
            wgpu::util::TextureDataOrder::LayerMajor,
            bytemuck::cast_slice(&cells),
        );
        Self {
            p: p.clone(),
            strength,
            table: texture.create_view(&Default::default()),
            table_size: side,
            extra: gpu.no_extras.clone(),
            needs: Needs::default(),
            stretch: 1.0,
            stamp: None,
            sheet: None,
            edit: None,
            curves: None,
            under: None,
            deep: None,
        }
    }
}
