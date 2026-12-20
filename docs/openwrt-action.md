# 在 GitHub Action 里手动编译

软件包由 GitHub Actions 手动触发构建。产物会上传到该次运行的 **Artifacts**；触发时也可以选择是否在编译完成后同步发布 Release。

1. 打开仓库的 **Actions** 页 → 左侧选 **「编译插件包」**
2. 点 **Run workflow**，三个下拉框决定这一次编什么：

| 下拉框 | 可选值 | 说明 |
|---|---|---|
| `arch` | `all` / `aarch64_cortex-a53` / `aarch64_generic` / `x86_64` | 目标架构 |
| `sdk` | `all` / `openwrt-24.10` / `openwrt-25.12` | SDK 版本，**决定包格式** |
| `release` | `false` / `true` | 是否在编译完成后创建或更新 GitHub Release；默认 `false` 只保留 Actions 产物 |

默认 `all` 会编全部 6 个组合（3 架构 × 2 SDK）。只验一个组合时各选一项，耗时与流量能压到六分之一。

3. 跑完后在该次运行的 **Artifacts** 区下载，产物名形如 `appdpi-x86_64-openwrt-24.10`，里面是 `.ipk`（24.10）或 `.apk`（25.12）。
   如果选择了 `release=true`，工作流末尾还会把全部矩阵产物发布到同一版本的 GitHub Release。

**包格式由 SDK 决定**：24.10 分支用 `opkg`，产物是 `.ipk`；25.12 起用 `apk`，产物是 `.apk`。同一份包定义编两种格式。

本地也可以使用 SDK 脚本构建：

```sh
sh scripts/sdk-build.sh <源码根> <产物目录>
```

本地构建与软件包安装说明见 [openwrt-packages.md](openwrt-packages.md)。
