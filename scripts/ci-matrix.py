#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""按手动触发选定的架构与 SDK 生成 GitHub Actions 的构建矩阵。

用法（CI 里由工作流调用，本地也能直接跑）：

```sh
python3 scripts/ci-matrix.py --arch all --sdk all
python3 scripts/ci-matrix.py --arch x86_64 --sdk openwrt-25.12
```

输出是单行 JSON：`{"include": [{"arch": ..., "sdk": ..., "pkg_ext": ...}, ...]}`，
交给 `strategy.matrix: ${{ fromJSON(...) }}`。

包格式由 SDK 决定而不是另设选项：24.10 分支用 opkg，产物是 `.ipk`；25.12 用
apk，产物是 `.apk`。同一份包定义编两种格式，所以 `pkg_ext` 是推导出来的，
让用户同时选「SDK」和「格式」只会造出互相矛盾的组合。
"""

from __future__ import annotations

import argparse
import json
import sys

# 架构与 SDK 的对应关系就是镜像 tag：ghcr.io/openwrt/sdk:<arch>-<sdk>
ARCHES = ("aarch64_cortex-a53", "aarch64_generic", "x86_64")
SDKS = ("openwrt-24.10", "openwrt-25.12")
PKG_EXT = {"openwrt-24.10": "ipk", "openwrt-25.12": "apk"}


def build(arch: str, sdk: str) -> dict[str, list[dict[str, str]]]:
    arches = ARCHES if arch == "all" else (arch,)
    sdks = SDKS if sdk == "all" else (sdk,)
    bad = [a for a in arches if a not in ARCHES]
    if bad:
        raise SystemExit(f"不支持的架构：{', '.join(bad)}；可选 {', '.join(ARCHES)}")
    bad = [s for s in sdks if s not in SDKS]
    if bad:
        raise SystemExit(f"不支持的 SDK：{', '.join(bad)}；可选 {', '.join(SDKS)}")
    return {
        "include": [
            {"arch": a, "sdk": s, "pkg_ext": PKG_EXT[s]} for s in sdks for a in arches
        ]
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="生成出包矩阵")
    ap.add_argument("--arch", default="all", help="目标架构，all 表示全部")
    ap.add_argument("--sdk", default="all", help="SDK 版本，all 表示全部")
    ap.add_argument("--count", action="store_true", help="只输出组合个数")
    args = ap.parse_args()
    m = build(args.arch, args.sdk)
    if args.count:
        print(len(m["include"]))
        return 0
    # 单行输出：GITHUB_OUTPUT 按行解析，多行会把 JSON 拆坏
    print(json.dumps(m, separators=(",", ":"), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
