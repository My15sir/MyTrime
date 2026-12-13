// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// librime 以静态库方式合并插件（BUILD_MERGED_PLUGINS=ON）时，插件的模块注册依赖
// 各 TU 里的静态构造函数；链接器只保留"被引用"的目标文件，因此需要显式引用
// rime_require_module_* 把对应 TU 拉进来。等价于 Android 的
// app/src/main/jni/librime_jni/rime_jni.cc 里的 declare_librime_module_dependencies()。
//
// 注意：RIME_REGISTER_MODULE 宏展开的是 C++ 函数（模块 TU 为 .cc 且没有
// extern "C"），所以这里也必须用 C++ 声明；只有对外的入口用 extern "C"。

#include "mytrime_rime_modules.h"

#include <rime_api.h>

extern void rime_require_module_lua();
extern void rime_require_module_octagram();
extern void rime_require_module_predict();

extern "C" void mytrime_rime_require_modules(void) {
  rime_require_module_lua();
  rime_require_module_octagram();
  rime_require_module_predict();
}
