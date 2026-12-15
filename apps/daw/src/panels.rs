//! ミキサー下部のパネル矩形。左上原点の論理 px で扱う。

use crate::{fxpanel, mixer::Rect, palette, theme, tones};
use studio_core::{Tone, TrackEffect};

pub const LABEL_Y: f32 = 8.0;
const GAP: f32 = 12.0;
const SAMPLER_HEIGHT: f32 = 108.0;
// 左余白と鍵盤右の音名表示。鍵の間隔は 20〜30 px。
const KEYBOARD_MARGIN: f32 = 160.0;
const MIN_KEYS_WIDTH: f32 = 13.0 * 20.0;

pub struct LowerPanels {
    pub color: Rect,
    pub tones: Rect,
    pub effects: Rect,
    pub sampler: Rect,
}

impl LowerPanels {
    pub fn keyboard(&self) -> Rect {
        let s = self.sampler;
        Rect {
            x: s.x + 16.0,
            y: s.y + if self.side_by_side() { 19.0 } else { 39.0 },
            w: (s.w - KEYBOARD_MARGIN).clamp(MIN_KEYS_WIDTH, 13.0 * 30.0),
            h: 34.0,
        }
    }

    pub fn side_by_side(&self) -> bool {
        self.sampler.x > self.color.x
    }
}

pub fn layout(
    width: f32,
    height: f32,
    tracks: usize,
    tones: &[Tone],
    slots: usize,
    selected: Option<&TrackEffect>,
) -> LowerPanels {
    let limit_x = width - 16.0;
    let panel = |top: f32, h| Rect {
        x: 8.0,
        y: top - LABEL_Y,
        w: limit_x,
        h,
    };
    let mut color = panel(palette::panel_top(tracks), palette::panel_height());
    let tones_panel = panel(
        tones::panel_top(tracks),
        tones::panel_height(tones, limit_x),
    );
    let effects = panel(
        fxpanel::panel_top(tracks, tones, limit_x),
        fxpanel::panel_height(slots, selected, limit_x),
    );
    // 下端に余裕がなければ、最後のスウォッチより右の空きを使う。
    // 両方向とも足りない場合も EFFECTS の下限を守る。
    let below = effects.y + effects.h + GAP;
    let last = palette::swatch_rect(0.0, palette::PaletteTarget::Track, theme::PALETTE.len());
    let right = last.x + last.w + GAP;
    let side_x = right + GAP;
    let side_w = color.x + color.w - side_x;
    let sampler = if height - SAMPLER_HEIGHT < below && side_w >= MIN_KEYS_WIDTH + KEYBOARD_MARGIN {
        color.w = right - color.x;
        Rect {
            x: side_x,
            y: color.y,
            w: side_w,
            h: color.h,
        }
    } else {
        Rect {
            x: color.x,
            y: (height - SAMPLER_HEIGHT).max(below),
            w: limit_x,
            h: SAMPLER_HEIGHT,
        }
    };
    LowerPanels {
        color,
        tones: tones_panel,
        effects,
        sampler,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn assert_disjoint(p: &LowerPanels) {
        let keys = p.keyboard();
        let s = p.sampler;
        assert!(keys.x >= s.x && keys.x + keys.w <= s.x + s.w);
        assert!(keys.y >= s.y + 16.0 && keys.y + keys.h <= s.y + s.h - 16.0);
        let panels = [
            ("COLOR", p.color),
            ("TONES", p.tones),
            ("EFFECTS", p.effects),
            ("SAMPLER", p.sampler),
        ];
        for (i, (name, a)) in panels.iter().enumerate() {
            for (other, b) in &panels[i + 1..] {
                assert!(
                    a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y,
                    "{name} {a:?} overlaps {other} {b:?}"
                );
            }
        }
    }

    #[test]
    fn default_window_shows_sampler_and_all_fx_rows() {
        for effect in [
            Some(TrackEffect::default_eq3()),
            Some(TrackEffect::default_delay()),
            Some(TrackEffect::default_reverb()),
            None,
        ] {
            let p = layout(960.0, 540.0, 1, &[], 2, effect.as_ref());
            assert_disjoint(&p);
            for r in [p.effects, p.sampler] {
                assert!(r.x >= 0.0 && r.x + r.w <= 960.0 && r.y >= 0.0 && r.y + r.h <= 540.0);
            }
            let last = palette::swatch_rect(
                palette::panel_top(1),
                palette::PaletteTarget::Clip,
                theme::PALETTE.len(),
            );
            assert!(last.x + last.w <= p.color.x + p.color.w);
        }
    }

    #[test]
    fn taller_window_keeps_sampler_at_bottom() {
        let p = layout(
            1280.0,
            720.0,
            2,
            &[],
            2,
            Some(&TrackEffect::default_delay()),
        );
        assert_disjoint(&p);
        assert!(p.sampler.y >= p.effects.y + p.effects.h);
        assert_eq!(p.sampler.y + p.sampler.h, 720.0);
    }

    #[test]
    fn extra_tracks_and_wrapped_chips_do_not_cover_sampler() {
        let tones: Vec<_> = (1..=20)
            .map(|id| Tone {
                id,
                name: format!("Tone {id:02}"),
                instrument: studio_core::Instrument::Sampler {
                    source: "a.wav".into(),
                    root_note: 60,
                },
            })
            .collect();
        for width in [960.0, 800.0, 640.0] {
            let p = layout(
                width,
                540.0,
                2,
                &tones,
                12,
                Some(&TrackEffect::default_delay()),
            );
            assert_disjoint(&p);
            if width >= 800.0 {
                assert!(p.sampler.y + p.sampler.h <= 540.0);
            }
        }
    }
}
