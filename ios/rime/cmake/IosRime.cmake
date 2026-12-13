# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# librime 1.18.0 + 合并插件（lua / octagram / predict）的 iOS 集成。
# 结构对照 app/src/main/jni/cmake/Rime.cmake，差异见各处注释。

if(NOT EXISTS "${IOS_TP}/librime/deps/spdlog/CMakeLists.txt")
  message(FATAL_ERROR "librime 1.18.0 需要 deps/spdlog，请先执行 "
                      "git -C ios/third_party/librime submodule update --init --recursive")
endif()

# librime 的 plugins/CMakeLists.txt 会 glob plugins/ 下的所有目录作为插件。
# 插件源码在 ios/third_party/ 下，这里建符号链接（与 Android 完全相同的机制）。
set(RIME_PLUGINS librime-lua librime-octagram librime-predict)

foreach(plugin ${RIME_PLUGINS})
  if(NOT EXISTS "${IOS_TP}/${plugin}/CMakeLists.txt")
    message(FATAL_ERROR "找不到插件 ${IOS_TP}/${plugin}，请先初始化对应子模块")
  endif()
  if(NOT EXISTS "${IOS_TP}/librime/plugins/${plugin}")
    file(CREATE_LINK "${IOS_TP}/${plugin}" "${IOS_TP}/librime/plugins/${plugin}"
         COPY_ON_ERROR SYMBOLIC)
  endif()
endforeach()

# librime-lua 的 in-tree lua 源码：把 Android 的 librime-lua-deps 链接成
# thirdparty（其内部布局为 <thirdparty>/lua5.4/lua.h，正是 librime-lua 期待的）。
if(NOT EXISTS "${JNI_DIR}/librime-lua-deps/lua5.4/lua.h")
  message(FATAL_ERROR "找不到 ${JNI_DIR}/librime-lua-deps/lua5.4/lua.h，请先初始化子模块")
endif()
if(NOT EXISTS "${IOS_TP}/librime/plugins/librime-lua/thirdparty")
  file(CREATE_LINK "${JNI_DIR}/librime-lua-deps"
       "${IOS_TP}/librime/plugins/librime-lua/thirdparty" COPY_ON_ERROR SYMBOLIC)
endif()

# octagram / predict 的 tools/ 会生成需要在 host 上执行的 CLI（build_grammar），
# 交叉编译时跳过；两个插件的 CMakeLists 都提供 option(BUILD_TOOLS)。
set(BUILD_TOOLS OFF CACHE BOOL "Build plugin tools" FORCE)

# librime 自身选项（BUILD_SHARED_LIBS / BUILD_TESTING 已在顶层设置）
option(BUILD_STATIC "" ON)
option(BUILD_TEST "" OFF)
option(BUILD_MERGED_PLUGINS "" ON)
option(ENABLE_EXTERNAL_PLUGINS "" OFF)
option(BUILD_SAMPLE "" OFF)
option(BUILD_DATA "" OFF)
option(ENABLE_LOGGING "" ON)
option(ALSO_LOG_TO_STDERR "" OFF)
option(ENABLE_ASAN "" OFF)

add_subdirectory("${IOS_TP}/librime" "${CMAKE_BINARY_DIR}/librime" EXCLUDE_FROM_ALL)

# --- lua 的 iOS 适配 -------------------------------------------------------
# lua 5.4 的 loslib.c 在 LUA_USE_POSIX 下用 system() 实现 os.execute，
# 而 iOS SDK 把 system() 标记为不可用，必须定义 LUA_USE_IOS 才会走
# l_system() 的桩实现（thirdparty/lua5.4/loslib.c:133-137）。
# 另注：luaconf.h:73-76 在 LUA_USE_IOS 下会顺带定义 LUA_USE_DLOPEN，
# 无法只靠 -D 关闭；librime-lua 自身的 CMakeLists 对非 WIN32 也已经加了
# LUA_USE_DLOPEN。iOS 的 libSystem 导出 dlopen/dlsym，编译链接均正常，
# 我们不调用 package.loadlib，因此保持上游行为、不做 submodule 内 patch。
if(TARGET rime-lua-objs)
  target_compile_definitions(rime-lua-objs PRIVATE LUA_USE_IOS)
else()
  message(FATAL_ERROR "未找到 rime-lua-objs 目标，librime-lua 插件未参与构建")
endif()

foreach(plugin_target rime-octagram-objs rime-predict-objs)
  if(NOT TARGET ${plugin_target})
    message(FATAL_ERROR "未找到 ${plugin_target} 目标，插件未参与构建")
  endif()
endforeach()

if(NOT TARGET rime-static)
  message(FATAL_ERROR "未找到 rime-static 目标，BUILD_SHARED_LIBS 必须为 OFF")
endif()
