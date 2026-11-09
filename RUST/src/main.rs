//! Native Rust Implementation of Acornsoft AVIATOR (1983 BBC Model B Edition - Spitfire Mk II).

pub mod controller;
pub mod cpu6502_math;
pub mod flight;
pub mod font;
pub mod game;
pub mod key_strip;
pub mod renderer;
pub mod sound;
pub mod world_data;

use eframe::egui;
use game::AviatorGame;
use std::path::PathBuf;

#[cfg(target_os = "macos")]
fn use_srgb_colour_space(cc: &eframe::CreationContext<'_>) {
    use objc2_app_kit::{NSColorSpace, NSView};
    use raw_window_handle::{HasWindowHandle, RawWindowHandle};

    let Ok(handle) = cc.window_handle() else { return };
    let RawWindowHandle::AppKit(appkit) = handle.as_raw() else { return };
    let view: &NSView = unsafe { appkit.ns_view.cast().as_ref() };
    if let Some(window) = view.window() {
        window.setColorSpace(Some(&NSColorSpace::sRGBColorSpace()));
    }
}

fn resolve_base_dir() -> PathBuf {
    if let Ok(exe) = std::env::current_exe() {
        // If running inside Acornsoft AVIATOR.app/Contents/MacOS/acornsoft_aviator,
        // base_dir is the parent of Acornsoft AVIATOR.app
        if let Some(macos_dir) = exe.parent() {
            if macos_dir.ends_with("Contents/MacOS") {
                if let Some(app_dir) = macos_dir.parent().and_then(|p| p.parent()) {
                    if let Some(project_dir) = app_dir.parent() {
                        return project_dir.to_path_buf();
                    }
                }
            }
            // If running from target/release/acornsoft_aviator, check if Cargo.toml is 2 levels up
            if let Some(root) = macos_dir.parent().and_then(|p| p.parent()) {
                if root.join("Cargo.toml").exists() {
                    return root.to_path_buf();
                }
            }
        }
    }
    std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."))
}

fn setup_custom_fonts(ctx: &egui::Context) {
    let mut fonts = egui::FontDefinitions::default();
    let candidates: &[(&str, u32)] = &[
        ("/System/Library/Fonts/Menlo.ttc", 1), // Menlo Bold
        ("/System/Library/Fonts/Menlo.ttc", 2),
        ("/System/Library/Fonts/Monaco.ttf", 0),
        ("/System/Library/Fonts/SFNSMono.ttf", 0),
        ("/Library/Fonts/SFNSMono.ttf", 0),
    ];
    for (path, font_index) in candidates {
        if let Ok(bytes) = std::fs::read(path) {
            let mut data = egui::FontData::from_owned(bytes);
            data.index = *font_index;
            fonts.font_data.insert("mac_hires_mono".to_owned(), data.into());
            fonts
                .families
                .entry(egui::FontFamily::Monospace)
                .or_default()
                .insert(0, "mac_hires_mono".to_owned());
            break;
        }
    }
    ctx.set_fonts(fonts);
}

fn main() -> eframe::Result {
    let base_dir = resolve_base_dir();
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("Acornsoft AVIATOR (1983 BBC Model B - Spitfire Mk II)")
            .with_inner_size([1024.0, 832.0]) // 1024x768 game canvas + 64px function key strip
            .with_min_inner_size([512.0, 416.0])
            .with_icon(egui::IconData::default()),
        ..Default::default()
    };

    eframe::run_native(
        "Acornsoft AVIATOR (1983 BBC Model B - Spitfire Mk II)",
        options,
        Box::new(move |cc| {
            #[cfg(target_os = "macos")]
            use_srgb_colour_space(cc);

            setup_custom_fonts(&cc.egui_ctx);

            cc.egui_ctx.all_styles_mut(|style| {
                style.spacing.window_margin = egui::Margin::ZERO;
            });

            Ok(Box::new(AviatorGame::new(base_dir)))
        }),
    )
}

#[cfg(test)]
mod tests {
    use crate::cpu6502_math::{adc8, sbc8, s8, s16, sine_16bit, u8, u16, RotationMatrices};
    use crate::flight::FlightModel;
    use crate::renderer::AviatorRenderer;
    use crate::world_data::{LINES, MAX_OBJ_DISTANCE, OBJECT_POINTS, POINTS, X_OBJECT_HI, X_OBJECT_LO, Z_OBJECT_HI, Z_OBJECT_LO};

    #[test]
    fn test_6502_math_helpers() {
        assert_eq!(u8(256), 0);
        assert_eq!(u8(-1), 255);
        assert_eq!(s8(255), -1);
        assert_eq!(s8(127), 127);
        assert_eq!(s8(128), -128);

        assert_eq!(u16(65536), 0);
        assert_eq!(u16(-1), 65535);
        assert_eq!(s16(65535), -1);
        assert_eq!(s16(32767), 32767);
        assert_eq!(s16(32768), -32768);

        let (res, c, _v) = adc8(250, 10, 0);
        assert_eq!(res, 4);
        assert_eq!(c, 1);

        let (res, c, _v) = sbc8(10, 5, 1);
        assert_eq!(res, 5);
        assert_eq!(c, 1);
    }

    #[test]
    fn test_sine_table() {
        assert_eq!(sine_16bit(0), 0);
        assert_eq!(sine_16bit(16384), 65535);
        assert_eq!(sine_16bit(32768), 0);
        assert_eq!(sine_16bit(49152), -65535);
    }

    #[test]
    fn test_rotation_matrices() {
        let mut rm = RotationMatrices::new();
        rm.compute(0, 0, 0);
        let (wx, wy, wz) = rm.body_to_world(0.0, 0.0, 100.0);
        assert!((wz - 100).abs() <= 2);
        let (_bx, _by, bz) = rm.world_to_body(wx as f64, wy as f64, wz as f64);
        assert!((bz - 100).abs() <= 2);
    }

    #[test]
    fn test_world_data_integrity() {
        assert_eq!(LINES.len(), 193);
        assert_eq!(POINTS.len(), 216);
        assert_eq!(OBJECT_POINTS.len(), 216);
        assert_eq!(MAX_OBJ_DISTANCE.len(), 40);
        assert_eq!(X_OBJECT_LO.len(), 40);
        assert_eq!(Z_OBJECT_LO.len(), 40);

        // Object 1 is the runway
        let rwy_x = (X_OBJECT_HI[1] << 8) | X_OBJECT_LO[1];
        let rwy_z = (Z_OBJECT_HI[1] << 8) | Z_OBJECT_LO[1];
        assert!(rwy_x > 0);
        assert!(rwy_z > 0);
    }

    #[test]
    fn test_flight_initial_state_and_controls() {
        let mut flight = FlightModel::new();
        assert_eq!(flight.on_ground, 1);
        assert_eq!(flight.uc_status, 1); // Gear down
        assert_eq!(flight.brakes_status, 1); // Brakes on
        assert_eq!(flight.engine_status, 0); // Engine off
        assert_eq!(flight.fuel, 65);
        assert!(flight.is_on_runway());

        // Start engine
        assert!(flight.toggle_engine());
        assert_eq!(flight.engine_status, 1);
        assert!(flight.throttle > 0);

        // Release brakes and advance throttle
        assert!(!flight.toggle_brakes());
        assert_eq!(flight.brakes_status, 0);
        flight.adjust_throttle(1000);
        assert!(flight.throttle >= 1000);

        // Advance simulation for 20 ticks
        for _ in 0..20 {
            flight.update_physics();
        }
        assert!(flight.z_velocity >= 0);
    }

    #[test]
    fn test_weapons_and_theme() {
        let mut flight = FlightModel::new();
        // Firing guns while parked at rest starts The Theme
        assert!(flight.trigger_guns());
        assert!(flight.theme_active);
        assert_eq!(flight.aliens.len(), 8);

        // Fire bullets
        flight.gun_timer = 0;
        flight.engine_status = 1;
        flight.brakes_status = 0;
        assert!(flight.trigger_guns());
        assert_eq!(flight.bullets.len(), 2);
    }

    #[test]
    fn test_renderer_dashboard_rom_decoding() {
        let renderer = AviatorRenderer::new(false, true);
        assert_eq!(renderer.dash_pixels.len(), (160 * 96) as usize);
        // Ensure not all black
        let non_black = renderer.dash_pixels.iter().filter(|&&c| c != (0, 0, 0)).count();
        assert!(non_black > 1000);
    }
}
