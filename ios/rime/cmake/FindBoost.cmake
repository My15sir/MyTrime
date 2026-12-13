# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# FindBoost 的 iOS 变体。Android 版（app/src/main/jni/cmake/FindBoost.cmake）假定
# boost 解压在 CMAKE_SOURCE_DIR 下；iOS 侧解压在 CMAKE_BINARY_DIR/boost，因此
# Boost_INCLUDE_DIRS 需要按 build 目录计算。CMAKE_MODULE_PATH 里 ios/rime/cmake
# 排在 jni/cmake 之前，保证本文件优先生效。

set(Boost_FOUND TRUE)

list(TRANSFORM BOOST_INCLUDE_LIBRARIES PREPEND Boost:: OUTPUT_VARIABLE
                                                       Boost_LIBRARIES)

set(Boost_INCLUDE_DIRS "")
# 只要“确实带 include/ 子目录”的库：boost 源码包的 libs/ 下还混有
# Jamfile.v2、index.html 等普通文件，直接拼 /include 会得到一堆不存在的路径。
file(
  GLOB __boost_lib_entries
  LIST_DIRECTORIES true
  RELATIVE "${CMAKE_BINARY_DIR}/boost/libs"
  "${CMAKE_BINARY_DIR}/boost/libs/*")

foreach(__lib ${__boost_lib_entries})
  if(IS_DIRECTORY "${CMAKE_BINARY_DIR}/boost/libs/${__lib}/include")
    list(APPEND Boost_INCLUDE_DIRS "${CMAKE_BINARY_DIR}/boost/libs/${__lib}/include")
  endif()
endforeach()

unset(__boost_lib_entries)
unset(__lib)
