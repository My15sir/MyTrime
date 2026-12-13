# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# iOS 超级工程：boost + yaml-cpp + snappy + leveldb + marisa-trie + OpenCC
# + librime 1.18.0（合并 lua / octagram / predict 插件）
#
# 与 Android 的 app/src/main/jni/CMakeLists.txt 保持结构一致，差异点见各处注释。
# 本工程只产出静态库，由 ios/Scripts/build-librime.sh 逐 slice 构建后合并进
# CRime.xcframework。

cmake_minimum_required(VERSION 3.25)

# 默认部署目标；build-librime.sh 会显式传 -DCMAKE_OSX_DEPLOYMENT_TARGET。
# 必须在 project() 之前设定，否则编译器探测阶段不带这个值。
if(NOT DEFINED CMAKE_OSX_DEPLOYMENT_TARGET OR "${CMAKE_OSX_DEPLOYMENT_TARGET}" STREQUAL "")
  set(CMAKE_OSX_DEPLOYMENT_TARGET "16.0" CACHE STRING "iOS deployment target")
endif()

project(mytrime-rime LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE OFF)

# 目录约定
#   IOS_TP  : ios/third_party
#   JNI_DIR : app/src/main/jni（复用 Android 的 lua 源码与 snappy 子模块）
set(IOS_TP "${CMAKE_CURRENT_SOURCE_DIR}/../third_party" CACHE PATH "ios/third_party")
set(JNI_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../app/src/main/jni" CACHE PATH "app/src/main/jni")

# 先找本目录的 Find*.cmake（Boost 需要指向 build 目录），
# 再复用 Android 的 cmake 模块（FindYamlCpp/FindLevelDb/FindMarisa/FindOpencc/FindGlog）。
set(CMAKE_MODULE_PATH
    "${CMAKE_CURRENT_SOURCE_DIR}/cmake"
    "${JNI_DIR}/cmake"
    ${CMAKE_MODULE_PATH})

if(NOT EXISTS "${IOS_TP}/librime/CMakeLists.txt")
  message(FATAL_ERROR "找不到 ${IOS_TP}/librime，请先初始化 ios/third_party/librime 子模块")
endif()
if(NOT EXISTS "${JNI_DIR}/snappy/CMakeLists.txt")
  message(FATAL_ERROR "找不到 ${JNI_DIR}/snappy，请先初始化 app/src/main/jni/snappy 子模块")
endif()

# iOS 上不允许（也不必要）加 GNU ld 专有选项 --hash-style / --build-id，
# 与 Android 的 add_link_options("LINKER:--hash-style=both,--build-id=none") 相反：
# 这里刻意什么都不加，ld64 不认识这些参数。

# CMAKE_SYSTEM_NAME=iOS 时 CMake 默认把可执行目标当作 MACOSX_BUNDLE，依赖里任何
# 不带 BUNDLE DESTINATION 的 install(TARGETS <exe>) 都会让 configure 失败。
# 本工程只产出静态库，统一关闭。
set(CMAKE_MACOSX_BUNDLE OFF)

# 通用选项：全部静态、不构建测试
option(BUILD_SHARED_LIBS "" OFF)
option(BUILD_TESTING "" OFF)
set(BUILD_TESTING OFF CACHE BOOL "" FORCE)

# ---------------------------------------------------------------- boost
# boost 1.89.0 的 CMake 源码包（与 Android 同 URL / 同 SHA256 / 同组件列表）
include(IosBoost)

# ---------------------------------------------------------------- yaml-cpp
option(YAML_CPP_BUILD_TOOLS "" OFF)
option(YAML_CPP_BUILD_TESTS "" OFF)
option(YAML_CPP_INSTALL "" OFF)
add_subdirectory("${IOS_TP}/librime/deps/yaml-cpp" "${CMAKE_BINARY_DIR}/yaml-cpp"
                 EXCLUDE_FROM_ALL)

# ---------------------------------------------------------------- snappy
# leveldb 的压缩后端；源码复用 Android 子模块
option(SNAPPY_BUILD_TESTS "" OFF)
option(SNAPPY_BUILD_BENCHMARKS "" OFF)
option(SNAPPY_INSTALL "" OFF)
add_subdirectory("${JNI_DIR}/snappy" "${CMAKE_BINARY_DIR}/snappy" EXCLUDE_FROM_ALL)

# ---------------------------------------------------------------- leveldb
# 预先声明 HAVE_SNAPPY：leveldb 的 check_library_exists(snappy ...) 在交叉编译的
# configure 阶段无法链接尚未构建的 libsnappy.a，CheckLibraryExists.cmake 只在变量
# 未定义时才真正去试，因此这里直接给定（与 Android 相同做法）。
set(HAVE_SNAPPY TRUE)
option(LEVELDB_BUILD_TESTS "" OFF)
option(LEVELDB_BUILD_BENCHMARKS "" OFF)
option(LEVELDB_INSTALL "" OFF)
add_subdirectory("${IOS_TP}/librime/deps/leveldb" "${CMAKE_BINARY_DIR}/leveldb"
                 EXCLUDE_FROM_ALL)

# ---------------------------------------------------------------- marisa-trie
# 命令行工具（marisa-build 等）iOS 上无用，且其 install 规则缺 BUNDLE DESTINATION；
# 与 librime deps.mk 的 -DENABLE_TOOLS=OFF 一致。
set(ENABLE_TOOLS OFF CACHE BOOL "" FORCE)
add_subdirectory("${IOS_TP}/librime/deps/marisa-trie" "${CMAKE_BINARY_DIR}/marisa-trie"
                 EXCLUDE_FROM_ALL)

# ---------------------------------------------------------------- OpenCC
# 用 librime 自带的 deps/opencc（1.2.0），关闭测试、文档、jieba 插件与安装规则。
# 注意：OpenCC 的 data/ 目录会注册一个 ALL 目标 Dictionaries，它要在构建期运行
# 交叉编译出来的 opencc_dict 生成 .ocd2 —— 在 macOS 上无法执行。这里给 opencc
# 加 EXCLUDE_FROM_ALL，并且构建脚本只显式构建 rime-static / rime-ios-modules，
# 双重保证不会触发该目标。
set(LIBMARISA marisa)
option(USE_SYSTEM_MARISA "" ON)
option(OPENCC_ENABLE_INSTALL "" OFF)
option(ENABLE_GTEST "" OFF)
option(BUILD_DOCUMENTATION "" OFF)
option(BUILD_OPENCC_JIEBA_PLUGIN "" OFF)
option(BUILD_PYTHON "" OFF)
add_subdirectory("${IOS_TP}/librime/deps/opencc" "${CMAKE_BINARY_DIR}/opencc"
                 EXCLUDE_FROM_ALL)

# OpenCC 不把生成的头文件放进 include 目录，这里手动拷贝（参照
# app/src/main/jni/cmake/OpenccWorkarounds.cmake，路径改为 iOS 侧源码树）。
file(GLOB LIBOPENCC_HEADERS "${IOS_TP}/librime/deps/opencc/src/*.hpp"
     "${CMAKE_BINARY_DIR}/opencc/src/opencc_config.h")
if(NOT LIBOPENCC_HEADERS)
  message(FATAL_ERROR "OpenCC 头文件拷贝失败：${IOS_TP}/librime/deps/opencc/src/*.hpp 为空")
endif()
file(COPY ${LIBOPENCC_HEADERS} DESTINATION "${CMAKE_BINARY_DIR}/include/opencc")

# librime 需要 X11/keysym.h（随源码分发）；交叉编译时 find_path 找不到，
# 显式给出（与 Android 相同）。
set(X11Keysym "${IOS_TP}/librime/include")
include_directories("${X11Keysym}")

# ---------------------------------------------------------------- librime + 插件
include(IosRime)

# ---------------------------------------------------------------- 模块显式引用
# librime 以静态库方式合并插件时，插件的模块注册依赖 TU 级静态构造函数；
# 若最终 App 只链接 CRime 的 .a，链接器可能因为"没人引用"而裁掉这些 TU。
# 因此额外提供一个显式引用三个 rime_require_module_* 的静态库。
add_library(rime-ios-modules STATIC "${CMAKE_CURRENT_SOURCE_DIR}/rime_ios_modules.cc")
# librime 用的是目录级 include_directories()，不会随 target 传播，这里显式给出。
target_include_directories(rime-ios-modules PRIVATE
                           "${CMAKE_CURRENT_SOURCE_DIR}"
                           "${IOS_TP}/librime/src"
                           "${IOS_TP}/librime/include")
target_link_libraries(rime-ios-modules PRIVATE rime-static)
set_target_properties(rime-ios-modules PROPERTIES
                      ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")

# iOS 上 rime-static 不需要 PIC（静态库，非 dylib），也不需要 -ffile-prefix-map
# 之外的任何 GNU 专有参数。
if(TARGET rime-static)
  target_compile_options(rime-static PRIVATE "-Wno-error=deprecated-declarations")
endif()
