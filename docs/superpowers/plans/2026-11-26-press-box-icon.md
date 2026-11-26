# Press Box Icon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Use the approved Press Box drawing as Spotter's iPhone and iPad icon.

**Architecture:** Populate the existing universal AppIcon slot. Both app configurations already select it.

**Tech Stack:** PNG, Xcode asset catalog.

**Spec:** [Press Box design and vector master](../specs/2026-11-26-press-box-design.md)

## Global Constraints

No changes to runtime code, project settings, deployment targets or dependencies.

## Review Focus

Check square dimensions, no alpha channel, navy corners, two distinct pupils at Home Screen size and compilation of the named icon.

### Task 1: Populate and verify the icon

- [ ] Confirm `Spotter/Assets.xcassets/AppIcon.appiconset/Contents.json` has no filename.
- [ ] Render the spec's SVG as an opaque sRGB `PressBox.png` in that directory and reference it from the universal slot.
- [ ] Verify with `sips` that width and height are 1024 and `hasAlpha` is `no`; inspect a reduced copy for navy corners and two lime pupils.
- [ ] Compile the app asset catalog with `actool` for iPhone and iPad, using `--app-icon AppIcon`, and verify the partial plist declares AppIcon.
- [ ] Commit only the icon and catalog change.
