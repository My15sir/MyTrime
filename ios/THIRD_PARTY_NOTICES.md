<!--
SPDX-FileCopyrightText: 2026 MyTrime contributors

SPDX-License-Identifier: GPL-3.0-or-later
-->

# MyTrime iOS 第三方组件与数据许可声明（THIRD_PARTY_NOTICES）

本文件对应 `ios/Vendor/CRime.xcframework` 中实际编译/链接的第三方代码，以及随 App 打包的 Rime 共享数据。
许可证与版权行均从仓库内对应 LICENSE/COPYING/文件头读取；仓库内没有的（Boost 下载归档、未初始化子模块 snappy）已注明核对来源。
本文件不改变 MyTrime 自身（GPL-3.0-or-later）的许可。

## 1. 链接进 CRime.xcframework 的组件

| 组件 | 许可证 | 版权行 | 许可证文本来源文件 |
|---|---|---|---|
| librime 1.18.0（commit 1c0a468e） | BSD-3-Clause | Copyright (c) 2014, RIME Developers | `ios/third_party/librime/LICENSE` |
| librime-lua（commit 6da5d6ce） | BSD-3-Clause | Copyright (c) 2021, librime-lua Developers | `ios/third_party/librime-lua/LICENSE` |
| librime-octagram（commit 57d18b9f） | BSD-3-Clause | Copyright (c) 2014, RIME Developers | `ios/third_party/librime-octagram/LICENSE` |
| librime-predict（commit 920bd41e） | BSD-3-Clause | Copyright (c) 2023, RIME Developers | `ios/third_party/librime-predict/LICENSE` |
| Lua 5.4.6 | MIT | Copyright (C) 1994-2023 Lua.org, PUC-Rio. | `app/src/main/jni/librime-lua-deps/lua5.4/lua.h（文件末尾第 499–520 行版权与许可声明；该子模块内无独立 LICENSE 文件）` |
| Boost 1.89.0 | Boost Software License 1.0 | LICENSE_1_0.txt 本身无统一版权行；版权归各 Boost 贡献者，见源码头 | `ios/rime/cmake/IosBoost.cmake（构建期下载的 boost-1.89.0-cmake 归档内 LICENSE_1_0.txt；仓库内无该文件）` |
| leveldb（librime deps） | BSD-3-Clause | Copyright (c) 2011 The LevelDB Authors. All rights reserved. | `ios/third_party/librime/deps/leveldb/LICENSE` |
| marisa-trie 0.3.1 | BSD-2-Clause OR LGPL-2.1-or-later | Copyright (c) 2010-2025, Susumu Yata | `ios/third_party/librime/deps/marisa-trie/COPYING.md` |
| OpenCC（librime deps/opencc） | Apache-2.0 | Apache-2.0 全文无版权行；源码头署名 Copyright 2010-2020 Carbo Kuo <byvoid@byvoid.com> | `ios/third_party/librime/deps/opencc/LICENSE（版权行见 ios/third_party/librime/deps/opencc/CMakeLists.txt）` |
| yaml-cpp 0.9.0 | MIT | Copyright (c) 2008-2015 Jesse Beder. | `ios/third_party/librime/deps/yaml-cpp/LICENSE` |
| snappy（commit 32ded457） | BSD-3-Clause | Copyright 2011, Google Inc. All rights reserved. | `app/src/main/jni/snappy/COPYING（子模块当前未初始化；按 gitlink 锁定 commit 从上游同名 COPYING 核对）` |
| spdlog 1.17.0 | MIT | Copyright (c) 2016 - present, Gabi Melman and spdlog contributors. | `ios/third_party/librime/deps/spdlog/LICENSE` |
| fmt 12.1.0（spdlog 内含） | MIT（含编译嵌入例外） | Copyright (c) 2012 - present, Victor Zverovich and {fmt} contributors | `ios/third_party/librime/deps/spdlog/include/spdlog/fmt/bundled/fmt.license.rst` |
| darts-clone 0.32（librime include/darts.h，实际编入 librime） | BSD-3-Clause | Copyright (c) 2008-2013, Susumu Yata | `ios/third_party/librime/include/COPYING.darts-clone` |

说明：
- 仅测试用途的 googletest / benchmark / pybind11 未编入 `CRime.xcframework`，不在此列。
- `darts-clone` 虽未在原任务清单中单列，但 `librime/include/darts.h` 在 librime 构建中被实际编译，故一并列出。
- `marisa-trie` 实际使用父工程已构建的 `marisa` 目标（0.3.1）；`OpenCC` 内自带的 `deps/marisa-*` 副本未单独链接。

## 2. Rime 数据（app/src/main/assets/shared）

| 文件 | 来源 | 许可/版权 |
|---|---|---|
| `app/src/main/assets/shared/mytrime.trime.yaml` | 本仓库共享的 Trime 主题配置（文件头标注 Trime custom style settings） | 文件头 SPDX：GPL-3.0-or-later；Copyright 2015 - 2024 Rime community |
| `app/src/main/assets/shared/rime.lua` | MyTrime 自有 Lua 过滤器（日期/时间） | 文件头 SPDX：GPL-3.0-or-later；Copyright 2026 MyTrime contributors |
| `app/src/main/assets/shared/default.yaml` | Rime 默认配置（MyTrime 调整 schema_list 等；文件头仅写 Rime default settings） | 文件头无 SPDX/许可声明，来源与适用许可待确认 |
| `app/src/main/assets/shared/symbols.yaml` | Rime 标点符号配置（文件头 Rime's punctuation and symbols） | 来源/许可待确认（文件头无 SPDX） |
| `app/src/main/assets/shared/double_pinyin_flypy.schema.yaml` | Rime 小鹤双拼方案；文件头署名 double pinyin layout by 鶴 / Rime schema by 佛振 | 文件头无许可声明，来源与适用许可（含 1.0-mytrime 改动）待确认 |
| `app/src/main/assets/shared/pinyin_simp.dict.yaml` | Rime 袖珍简化字拼音词库（无文件头；名称与上游 rime/rime-pinyin-simp 对应） | 来源/许可待确认（文件头无许可；仓库内无上游 LICENSE 副本） |
| `cn_dicts/{8105,base,ext,others}.dict.yaml`（构建期下载，编译进 `mytrime_pinyin.*.bin`） | 雾凇拼音 https://github.com/iDvel/rime-ice ，提交 `1b6b7d8f02889df9a7fb17e6597bcb4b3835c8f9` | GPL-3.0 |
| `app/src/main/assets/shared/PY_c.schema.yaml` | MyTrime 随仓库引入的全拼方案（commit 0b4ff548） | 无文件头，来源/许可待确认 |
| `app/src/main/assets/shared/PY_c.dict.yaml` | MyTrime 随仓库引入的全拼词库（commit 0b4ff548） | 无文件头，来源/许可待确认 |
| `app/src/main/assets/shared/tigress.schema.yaml` | 虎码方案（schema 名“虎码官方词库”） | 无文件头，上游分发仓库/许可待确认 |
| `app/src/main/assets/shared/tigress.dict.yaml` | 虎码词库（use/import 关联的官方词库文件） | 无文件头，来源/许可待确认 |
| `app/src/main/assets/shared/tigress_ci.dict.yaml` | 虎码词库（tigress.dict.yaml 引用的词频表） | 无文件头，来源/许可待确认 |
| `app/src/main/assets/shared/tigress_simp_ci.dict.yaml` | 虎码词库（tigress.dict.yaml 引用的简词表） | 无文件头，来源/许可待确认 |
| `app/src/main/assets/shared/tigress.extended.dict.yaml` | 虎码扩展词库（文件头 Rime dictionary: tiger.extended） | 无 SPDX，来源/许可待确认 |
| `app/src/main/assets/shared/opencc/emoji.json` | OpenCC 转换配置（将 emoji_word 等改为 emoji.txt 的本地配置） | 无版权头，配置许可待确认（OpenCC 为 Apache-2.0） |
| `app/src/main/assets/shared/opencc/emoji.txt` | 中文到 Emoji 转换词典（无文件头；格式与 rime/rime-emoji 数据对应） | 来源/许可待确认（文件头无许可；仓库内无上游 LICENSE 副本） |

> P6 起 iOS 精简数据集（`ios/Scripts/assemble-rime-data.sh` 组装，覆盖文件在 `ios/RimeData/`）只打包上表中的 `double_pinyin_flypy.schema.yaml`、`pinyin_simp.dict.yaml`、`tigress*.yaml`、`symbols.yaml`、`rime.lua`、`opencc/` 与改写过反查的 `default.yaml` / `tigress.schema.yaml`；`PY_c.*` 与 `mytrime.trime.yaml` 不再进入 iOS App（`mytrime.trime.yaml` 仅在构建期用于生成配色 JSON）。`ios/RimeData/` 两份覆盖文件由本仓库修改，许可与来源同上表对应文件（GPL-3.0-or-later / 待确认项同源）。

标注“待确认”的文件系仓库内无版权头且提交记录未附来源说明，未臆造许可；发布前应向上游方案/词库维护者确认。

## 3. 许可证全文

### librime 1.18.0（commit 1c0a468e）

- 许可证：BSD-3-Clause
- 版权：Copyright (c) 2014, RIME Developers
- 来源：`ios/third_party/librime/LICENSE`

```text
Copyright (c) 2014, RIME Developers
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

  * Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.

  * Redistributions in binary form must reproduce the above copyright
    notice, this list of conditions and the following disclaimer in
    the documentation and/or other materials provided with the
    distribution.

  * Neither the name of the copyright holder nor the names of its
    contributors may be used to endorse or promote products derived
    from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### librime-lua（commit 6da5d6ce）

- 许可证：BSD-3-Clause
- 版权：Copyright (c) 2021, librime-lua Developers
- 来源：`ios/third_party/librime-lua/LICENSE`

```text
Copyright (c) 2021, librime-lua Developers
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

  * Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.

  * Redistributions in binary form must reproduce the above copyright
    notice, this list of conditions and the following disclaimer in
    the documentation and/or other materials provided with the
    distribution.

  * Neither the name of the copyright holder nor the names of its
    contributors may be used to endorse or promote products derived
    from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### librime-octagram（commit 57d18b9f）

- 许可证：BSD-3-Clause
- 版权：Copyright (c) 2014, RIME Developers
- 来源：`ios/third_party/librime-octagram/LICENSE`

```text
Copyright (c) 2014, RIME Developers
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

  * Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.

  * Redistributions in binary form must reproduce the above copyright
    notice, this list of conditions and the following disclaimer in
    the documentation and/or other materials provided with the
    distribution.

  * Neither the name of the copyright holder nor the names of its
    contributors may be used to endorse or promote products derived
    from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### librime-predict（commit 920bd41e）

- 许可证：BSD-3-Clause
- 版权：Copyright (c) 2023, RIME Developers
- 来源：`ios/third_party/librime-predict/LICENSE`

```text
BSD 3-Clause License

Copyright (c) 2023, RIME Developers

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### Lua 5.4.6

- 许可证：MIT
- 版权：Copyright (C) 1994-2023 Lua.org, PUC-Rio.
- 来源：`app/src/main/jni/librime-lua-deps/lua5.4/lua.h（文件末尾第 499–520 行版权与许可声明；该子模块内无独立 LICENSE 文件）`

```text
/******************************************************************************
* Copyright (C) 1994-2023 Lua.org, PUC-Rio.
*
* Permission is hereby granted, free of charge, to any person obtaining
* a copy of this software and associated documentation files (the
* "Software"), to deal in the Software without restriction, including
* without limitation the rights to use, copy, modify, merge, publish,
* distribute, sublicense, and/or sell copies of the Software, and to
* permit persons to whom the Software is furnished to do so, subject to
* the following conditions:
*
* The above copyright notice and this permission notice shall be
* included in all copies or substantial portions of the Software.
*
* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
* EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
* MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
* IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
* CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
* TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
* SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
******************************************************************************/


#endif
```

### Boost 1.89.0

- 许可证：Boost Software License 1.0
- 版权：LICENSE_1_0.txt 本身无统一版权行；版权归各 Boost 贡献者，见源码头
- 来源：`ios/rime/cmake/IosBoost.cmake（构建期下载的 boost-1.89.0-cmake 归档内 LICENSE_1_0.txt；仓库内无该文件）`

```text
Boost Software License - Version 1.0 - August 17th, 2003

Permission is hereby granted, free of charge, to any person or organization
obtaining a copy of the software and accompanying documentation covered by
this license (the "Software") to use, reproduce, display, distribute,
execute, and transmit the Software, and to prepare derivative works of the
Software, and to permit third-parties to whom the Software is furnished to
do so, all subject to the following:

The copyright notices in the Software and this entire statement, including
the above license grant, this restriction and the following disclaimer,
must be included in all copies of the Software, in whole or in part, and
all derivative works of the Software, unless such copies or derivative
works are solely in the form of machine-executable object code generated by
a source language processor.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE, TITLE AND NON-INFRINGEMENT. IN NO EVENT
SHALL THE COPYRIGHT HOLDERS OR ANYONE DISTRIBUTING THE SOFTWARE BE LIABLE
FOR ANY DAMAGES OR OTHER LIABILITY, WHETHER IN CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
```

### leveldb（librime deps）

- 许可证：BSD-3-Clause
- 版权：Copyright (c) 2011 The LevelDB Authors. All rights reserved.
- 来源：`ios/third_party/librime/deps/leveldb/LICENSE`

```text
Copyright (c) 2011 The LevelDB Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### marisa-trie 0.3.1

- 许可证：BSD-2-Clause OR LGPL-2.1-or-later
- 版权：Copyright (c) 2010-2025, Susumu Yata
- 来源：`ios/third_party/librime/deps/marisa-trie/COPYING.md`

```text
### COPYING

libmarisa and its command line tools are licensed under BSD-2-Clause OR LGPL-2.1-or-later.

#### The BSD 2-clause license

Copyright (c) 2010-2025, Susumu Yata
All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

- Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
- Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

#### The LGPL 2.1 or any later version

marisa-trie - A static and space-efficient trie data structure.
Copyright (C) 2010-2025  Susumu Yata

This library is free software; you can redistribute it and/or
modify it under the terms of the GNU Lesser General Public
License as published by the Free Software Foundation; either
version 2.1 of the License, or (at your option) any later version.

This library is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
Lesser General Public License for more details.

You should have received a copy of the GNU Lesser General Public
License along with this library; if not, write to the Free Software
Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301  USA
```

### OpenCC（librime deps/opencc）

- 许可证：Apache-2.0
- 版权：Apache-2.0 全文无版权行；源码头署名 Copyright 2010-2020 Carbo Kuo <byvoid@byvoid.com>
- 来源：`ios/third_party/librime/deps/opencc/LICENSE（版权行见 ios/third_party/librime/deps/opencc/CMakeLists.txt）`

```text
Apache License
Version 2.0, January 2004
http://www.apache.org/licenses/

TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

1. Definitions.

"License" shall mean the terms and conditions for use, reproduction, and distribution as defined by Sections 1 through 9 of this document.

"Licensor" shall mean the copyright owner or entity authorized by the copyright owner that is granting the License.

"Legal Entity" shall mean the union of the acting entity and all other entities that control, are controlled by, or are under common control with that entity. For the purposes of this definition, "control" means (i) the power, direct or indirect, to cause the direction or management of such entity, whether by contract or otherwise, or (ii) ownership of fifty percent (50%) or more of the outstanding shares, or (iii) beneficial ownership of such entity.

"You" (or "Your") shall mean an individual or Legal Entity exercising permissions granted by this License.

"Source" form shall mean the preferred form for making modifications, including but not limited to software source code, documentation source, and configuration files.

"Object" form shall mean any form resulting from mechanical transformation or translation of a Source form, including but not limited to compiled object code, generated documentation, and conversions to other media types.

"Work" shall mean the work of authorship, whether in Source or Object form, made available under the License, as indicated by a copyright notice that is included in or attached to the work (an example is provided in the Appendix below).

"Derivative Works" shall mean any work, whether in Source or Object form, that is based on (or derived from) the Work and for which the editorial revisions, annotations, elaborations, or other modifications represent, as a whole, an original work of authorship. For the purposes of this License, Derivative Works shall not include works that remain separable from, or merely link (or bind by name) to the interfaces of, the Work and Derivative Works thereof.

"Contribution" shall mean any work of authorship, including the original version of the Work and any modifications or additions to that Work or Derivative Works thereof, that is intentionally submitted to Licensor for inclusion in the Work by the copyright owner or by an individual or Legal Entity authorized to submit on behalf of the copyright owner. For the purposes of this definition, "submitted" means any form of electronic, verbal, or written communication sent to the Licensor or its representatives, including but not limited to communication on electronic mailing lists, source code control systems, and issue tracking systems that are managed by, or on behalf of, the Licensor for the purpose of discussing and improving the Work, but excluding communication that is conspicuously marked or otherwise designated in writing by the copyright owner as "Not a Contribution."

"Contributor" shall mean Licensor and any individual or Legal Entity on behalf of whom a Contribution has been received by Licensor and subsequently incorporated within the Work.

2. Grant of Copyright License. Subject to the terms and conditions of this License, each Contributor hereby grants to You a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable copyright license to reproduce, prepare Derivative Works of, publicly display, publicly perform, sublicense, and distribute the Work and such Derivative Works in Source or Object form.

3. Grant of Patent License. Subject to the terms and conditions of this License, each Contributor hereby grants to You a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable (except as stated in this section) patent license to make, have made, use, offer to sell, sell, import, and otherwise transfer the Work, where such license applies only to those patent claims licensable by such Contributor that are necessarily infringed by their Contribution(s) alone or by combination of their Contribution(s) with the Work to which such Contribution(s) was submitted. If You institute patent litigation against any entity (including a cross-claim or counterclaim in a lawsuit) alleging that the Work or a Contribution incorporated within the Work constitutes direct or contributory patent infringement, then any patent licenses granted to You under this License for that Work shall terminate as of the date such litigation is filed.

4. Redistribution. You may reproduce and distribute copies of the Work or Derivative Works thereof in any medium, with or without modifications, and in Source or Object form, provided that You meet the following conditions:

   1. You must give any other recipients of the Work or Derivative Works a copy of this License; and

   2. You must cause any modified files to carry prominent notices stating that You changed the files; and

   3. You must retain, in the Source form of any Derivative Works that You distribute, all copyright, patent, trademark, and attribution notices from the Source form of the Work, excluding those notices that do not pertain to any part of the Derivative Works; and

   4. If the Work includes a "NOTICE" text file as part of its distribution, then any Derivative Works that You distribute must include a readable copy of the attribution notices contained within such NOTICE file, excluding those notices that do not pertain to any part of the Derivative Works, in at least one of the following places: within a NOTICE text file distributed as part of the Derivative Works; within the Source form or documentation, if provided along with the Derivative Works; or, within a display generated by the Derivative Works, if and wherever such third-party notices normally appear. The contents of the NOTICE file are for informational purposes only and do not modify the License. You may add Your own attribution notices within Derivative Works that You distribute, alongside or as an addendum to the NOTICE text from the Work, provided that such additional attribution notices cannot be construed as modifying the License.

You may add Your own copyright statement to Your modifications and may provide additional or different license terms and conditions for use, reproduction, or distribution of Your modifications, or for any such Derivative Works as a whole, provided Your use, reproduction, and distribution of the Work otherwise complies with the conditions stated in this License.

5. Submission of Contributions. Unless You explicitly state otherwise, any Contribution intentionally submitted for inclusion in the Work by You to the Licensor shall be under the terms and conditions of this License, without any additional terms or conditions. Notwithstanding the above, nothing herein shall supersede or modify the terms of any separate license agreement you may have executed with Licensor regarding such Contributions.

6. Trademarks. This License does not grant permission to use the trade names, trademarks, service marks, or product names of the Licensor, except as required for reasonable and customary use in describing the origin of the Work and reproducing the content of the NOTICE file.

7. Disclaimer of Warranty. Unless required by applicable law or agreed to in writing, Licensor provides the Work (and each Contributor provides its Contributions) on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied, including, without limitation, any warranties or conditions of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A PARTICULAR PURPOSE. You are solely responsible for determining the appropriateness of using or redistributing the Work and assume any risks associated with Your exercise of permissions under this License.

8. Limitation of Liability. In no event and under no legal theory, whether in tort (including negligence), contract, or otherwise, unless required by applicable law (such as deliberate and grossly negligent acts) or agreed to in writing, shall any Contributor be liable to You for damages, including any direct, indirect, special, incidental, or consequential damages of any character arising as a result of this License or out of the use or inability to use the Work (including but not limited to damages for loss of goodwill, work stoppage, computer failure or malfunction, or any and all other commercial damages or losses), even if such Contributor has been advised of the possibility of such damages.

9. Accepting Warranty or Additional Liability. While redistributing the Work or Derivative Works thereof, You may choose to offer, and charge a fee for, acceptance of support, warranty, indemnity, or other liability obligations and/or rights consistent with this License. However, in accepting such obligations, You may act only on Your own behalf and on Your sole responsibility, not on behalf of any other Contributor, and only if You agree to indemnify, defend, and hold each Contributor harmless for any liability incurred by, or claims asserted against, such Contributor by reason of your accepting any such warranty or additional liability.

END OF TERMS AND CONDITIONS
```

### yaml-cpp 0.9.0

- 许可证：MIT
- 版权：Copyright (c) 2008-2015 Jesse Beder.
- 来源：`ios/third_party/librime/deps/yaml-cpp/LICENSE`

```text
Copyright (c) 2008-2015 Jesse Beder.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

### snappy（commit 32ded457）

- 许可证：BSD-3-Clause
- 版权：Copyright 2011, Google Inc. All rights reserved.
- 来源：`app/src/main/jni/snappy/COPYING（子模块当前未初始化；按 gitlink 锁定 commit 从上游同名 COPYING 核对）`

```text
Copyright 2011, Google Inc.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

    * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
    * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

===

Some of the benchmark data in testdata/ is licensed differently:

 - fireworks.jpeg is Copyright 2013 Steinar H. Gunderson, and
   is licensed under the Creative Commons Attribution 3.0 license
   (CC-BY-3.0). See https://creativecommons.org/licenses/by/3.0/
   for more information.

 - kppkn.gtb is taken from the Gaviota chess tablebase set, and
   is licensed under the MIT License. See
   https://sites.google.com/site/gaviotachessengine/Home/endgame-tablebases-1
   for more information.

 - paper-100k.pdf is an excerpt (bytes 92160 to 194560) from the paper
   “Combinatorial Modeling of Chromatin Features Quantitatively Predicts DNA
   Replication Timing in _Drosophila_” by Federico Comoglio and Renato Paro,
   which is licensed under the CC-BY license. See
   http://www.ploscompbiol.org/static/license for more ifnormation.

 - alice29.txt, asyoulik.txt, plrabn12.txt and lcet10.txt are from Project
   Gutenberg. The first three have expired copyrights and are in the public
   domain; the latter does not have expired copyright, but is still in the
   public domain according to the license information
   (http://www.gutenberg.org/ebooks/53).
```

### spdlog 1.17.0

- 许可证：MIT
- 版权：Copyright (c) 2016 - present, Gabi Melman and spdlog contributors.
- 来源：`ios/third_party/librime/deps/spdlog/LICENSE`

```text
The MIT License (MIT)

Copyright (c) 2016 - present, Gabi Melman and spdlog contributors.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

-- NOTE: Third party dependency used by this software --
This software depends on the fmt lib (MIT License),
and users must comply to its license: https://raw.githubusercontent.com/fmtlib/fmt/master/LICENSE
```

### fmt 12.1.0（spdlog 内含）

- 许可证：MIT（含编译嵌入例外）
- 版权：Copyright (c) 2012 - present, Victor Zverovich and {fmt} contributors
- 来源：`ios/third_party/librime/deps/spdlog/include/spdlog/fmt/bundled/fmt.license.rst`

```text
Copyright (c) 2012 - present, Victor Zverovich and {fmt} contributors

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

--- Optional exception to the license ---

As an exception, if, as a result of your compiling your source code, portions
of this Software are embedded into a machine-executable object form of such
source code, you may redistribute such embedded portions in such object form
without including the above copyright and permission notices.
```

### darts-clone 0.32（librime include/darts.h，实际编入 librime）

- 许可证：BSD-3-Clause
- 版权：Copyright (c) 2008-2013, Susumu Yata
- 来源：`ios/third_party/librime/include/COPYING.darts-clone`

```text
Copyright (c) 2008-2013, Susumu Yata
All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

- Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer. 
- Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution. 
- Neither the name of the <ORGANIZATION> nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
