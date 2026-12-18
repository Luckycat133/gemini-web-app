---
version: "DESIGN.md 1.0"
name: "Gemini Web Studio — Google Gemini macOS Design System"
reference: "Material 3 Expressive + Google Gemini (getdesign.md / VoltAgent awesome-design-md)"
platform: "macOS 14+ (SwiftUI)"

colors:
  light:
    canvas: "#faf9f9"
    rail: "#ffffff"
    surface: "#ffffff"
    surface-chip: "#f2f0f0"
    surface-hover: "#e9e7e7"
    primary: "#9dd2ff"
    on-primary: "#000000"
    link: "#0b57d0"
    glow: "#c2e2fd"
    ink: "#1f1f1f"
    ink-black: "#000000"
    ink-muted: "#444746"
    ink-quiet: "#737373"
    positive: "#137333"
    warning: "#b06000"
    negative: "#b3261e"
  dark:
    canvas: "#131314"
    rail: "#1b1c1e"
    surface: "#1e1f20"
    surface-chip: "#282a2c"
    surface-hover: "#333639"
    primary: "#a8c7fa"
    on-primary: "#041e49"
    link: "#8ab4f8"
    glow: "#20406e"
    ink: "#e3e3e3"
    ink-black: "#ffffff"
    ink-muted: "#9aa0a6"
    ink-quiet: "#747a80"
    positive: "#81c995"
    warning: "#fdd663"
    negative: "#f28b82"

typography:
  display:
    size: 32px
    weight: 300
    lineHeight: 40px
  heading:
    size: 26px
    weight: 300
    lineHeight: 34px
  card-title:
    size: 15px
    weight: 500
    lineHeight: 20px
  body-lg:
    size: 16px
    weight: 400
    lineHeight: 23px
  body:
    size: 14px
    weight: 400
    lineHeight: 20px
  button:
    size: 13.5px
    weight: 500
    lineHeight: 18px
  label:
    size: 13px
    weight: 400
    lineHeight: 17px
  label-strong:
    size: 13px
    weight: 500
    lineHeight: 17px

rounded:
  none: 0px
  sm: 20px
  md: 28px
  lg: 32px
  xl: 40px
  full: 9999px

spacing:
  xxs: 4px
  xs: 8px
  sm: 12px
  md: 16px
  lg: 24px
  xl: 32px
  xxl: 40px

motion:
  spring-response: 0.32
  spring-damping: 0.84
---

# Gemini Web Studio — Design Philosophy (`DESIGN.md`)

This document is the single source of truth for **Gemini Web Studio**'s visual craft on macOS, grounded directly in **Google Material 3 Expressive** and the **Google Gemini** product language (`VoltAgent/awesome-design-md` Gemini specification + first-party `Gemini.app` macOS aesthetics).

## 1. Visual Theme & Atmosphere

Gemini feels calm, human, spacious, and effortless — never like a cramped developer dashboard wrapped in hairline boxes.

- **Product Shell as the Canvas**: A fixed borderless left rail (`248px`) sits beside a warm off-white canvas (`#FAF9F9` in Light) or deep obsidian canvas (`#131314` in Dark). **No divider line** separates the rail from the main area.
- **Aurora Hero Halo**: Behind the top focal hero sits a soft radial sky-blue glow (`#C2E2FD` in Light, translucent `#20406E` mist in Dark) that melts seamlessly into the canvas. It stays strictly inside the main area and **never** bleeds under the rail.
- **Zero Hairlines**: Cards, buttons, pills, status badges, and navigation rows use **zero outline borders**. Hierarchy comes purely from tonal surface contrast and whisper elevation shadows (`0 2px 16px rgba(0,0,0,0.04)` on cards, `0 8px 28px rgba(0,0,0,0.08)` on the floating `32px` hero pill).
- **Porcelain White App Icon**: Matches first-party macOS `Gemini.app` — a luminous white ceramic squircle carrying the lush 4-color Google Gemini sparkle (Red `#EA4335`, Yellow `#FBBC04`, Green `#34A853`, Blue `#4285F4`) with soft radial blending and gentle 3D bevel depth.

## 2. Color Discipline

- **Single Primary Fill**: Pale Sky Blue (`#9DD2FF` in Light with `#000000` ink; `#A8C7FA` in Dark with `#041E49` ink) is reserved strictly for the primary action pill (`Apply`, `Update & Relaunch`, `Refresh Cookies`). Never place white text on pale sky blue.
- **Secondary Controls**: Flat chip grey (`#F2F0F0` in Light / `#282A2C` in Dark) full pills — never outlined boxes.
- **Calm Semantic Dots**: Status states use small `7px` tinted dots inside soft tonal capsules instead of harsh warning triangles or neon borders.
- **Appearance Freedom**: Full Light, Dark, and System appearance support with a 1-click theme pill in the rail so macOS Dark Mode users can still preview or live in Gemini's signature warm off-white Light canvas.

## 3. Typography Rules

- **Light Display & Headings**: Display (`32pt`) and page titles (`26pt`) use `.light` weight (300/350), reading as serene and editorial rather than loud or heavy.
- **Medium Only on Controls & Card Titles**: Emphasis comes from `.medium` (`500`) at `13–15pt` on pills, active navigation rows, and card titles.
- **Tabular Numerals**: All live metrics, latencies, quotas, and queue counts use `.monospacedDigit()` at light `30–34pt` scale so updates never jitter horizontally.
- **No Uppercase Shouting**: Sentence/Title Case everywhere; no tracked all-caps labels.

## 4. Shape, Elevation & Motion

| Element | Corner Radius | Border | Elevation |
|---|---|---|---|
| Left Rail | `0px` | None | Level 0 (tonal contrast) |
| Metric & Section Cards | `28px` continuous | None | Level 1 soft shadow (Light) / tonal lift (Dark) |
| Floating Hero / Search Pill | `32px` continuous | None | Level 2 soft shadow + Aurora glow behind |
| Buttons, Chips, Badges, Nav Rows | `9999px` (`Capsule`) | None | Flat tonal fill, spring press `0.97` |

- **Motion**: Material 3 Expressive spring physics (`.spring(response: 0.32, dampingFraction: 0.84)`) on tab transitions, hover highlights, and sidebar collapse.

## 5. Do's and Don'ts

### Do
- Keep every view anchored by a light-weight header and generous `28px` horizontal breathing room.
- Use `GeminiHeroPill` (`32px`) for the single focal focal control (Base URL on Overview, Search/Filter bar on Logs).
- Use `28px` borderless tonal cards and full `Capsule()` controls everywhere.

### Don't
- Never wrap cards, pills, or badges in `1px` grey hairline strokes.
- Never use heavy `.bold` headings or dense walls of warning triangles.
- Never let the aurora glow cross under the left navigation rail.
