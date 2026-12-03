# DD Grab — 构建说明

- 目标 App：滴滴送货司机 `ExpressDriver` 2.22.75
- 构建：theos（`Randomblock1/theos-action@v1`），`ARCHS = arm64 arm64e`
- 产物：`dist/speedlimit.dylib`（CI 自动提交）
- 免 substrate：全部用 runtime 挂钩（`method_setImplementation` / `class_replaceMethod`）

## 模块
`DDTweakLoader` / `DDConfig` / `DDOrderCapture` / `DDFilterEngine` / `DDAutoGrab` /
`DDFloatWindow` / `DDLocationSpoofer` / `DDSecurityBypass`

## 使用
把 `dist/speedlimit.dylib` 放到 `/Library/MobileSubstrate/DynamicLibraries/JDMS.dylib`，
重启 ExpressDriver。
