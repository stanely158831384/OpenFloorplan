# Camera-only Floorplan with ARKit (No LiDAR)

## Feasibility

Short answer: **Yes, feasible for an MVP**, but with clear limits.

- If the goal is **"usable 2D floor plan + rough dimensions"**, ARKit camera-only path is achievable.
- If the goal is **"RoomPlan-grade automatic wall/door/window semantic model"**, camera-only cannot match LiDAR quality.

## What ARKit can do without LiDAR

- Visual-inertial tracking (pose estimation)
- Plane detection (horizontal/vertical, unstable in clutter)
- Feature point cloud (sparse)
- Scene depth:
  - Available only on some devices with depth-capable front camera / specific APIs, not universal as robust rear depth.

## Recommended Product Scope (Camera-only)

1. Guided capture flow
- User walks perimeter and points camera at wall-floor boundary.
- App shows tracking quality and capture progress.

2. Wall extraction strategy
- Use ARKit camera pose + hit-testing/plane anchors to collect wall candidates.
- Fit 2D wall segments in world coordinates (RANSAC/least squares).
- Snap near-orthogonal segments (90°/180° constraints) for cleaner floorplan.

3. Door/window handling
- Phase 1: manual placement on wall segment (tap to place door/window).
- Phase 2: optional Vision-based suggestion (not required for MVP).

4. Output
- 2D floorplan polygon + wall lengths
- Room label (single room / multi-room)
- Export PNG/SVG/PDF + archive metadata

## Architecture Proposal (fits current app)

- New provider: `ARKitCameraFloorplanProvider : MeasurementProvider`
- New domain object: `CameraFloorplanResult`
- Normalization layer maps to existing `ScanResult`
- Keep existing downstream pipeline unchanged (Scope/PDF/Email/Archive)

## Accuracy Expectations

- Typical error target for MVP: **5%–15%** depending on lighting, texture, user motion.
- Best conditions: good lighting, textured walls/floor, slow movement, clear corners.
- Worst conditions: blank walls, reflective surfaces, dark environments.

## Risk & Mitigation

1. Drift accumulation
- Mitigation: guided loop closure (return to start point), periodic re-anchoring.

2. Wall instability
- Mitigation: user-assisted corner confirmation + segment snapping.

3. Device variance
- Mitigation: capability guard and fallback to photo-based documentation mode.

## 4-Week Implementation Slice

### Week 1
- Implement `ARKitCameraFloorplanProvider` skeleton
- Build guided capture UI and state machine

### Week 2
- Add wall-segment fitting + orthogonal snapping
- Generate first 2D plan with wall dimensions

### Week 3
- Add manual door/window placement UI
- Integrate into existing archive and export payload

### Week 4
- Tune accuracy + QA on multiple non-LiDAR devices
- Polish PDF output and failure guidance

## Go/No-Go Decision

- **Go** if expectation is practical estimation and workflow continuity.
- **No-Go** if requirement is high-fidelity BIM-grade semantics equivalent to LiDAR RoomPlan.
