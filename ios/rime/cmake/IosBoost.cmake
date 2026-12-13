# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Boost 1.89.0 的 CMake 源码包集成（与 app/src/main/jni/cmake/Boost.cmake 同
# URL / 同 SHA256 / 同 BOOST_INCLUDE_LIBRARIES），差别只有解压位置：
# Android 解压到 CMAKE_SOURCE_DIR，iOS 侧不污染源码树，解压到 CMAKE_BINARY_DIR。
# 对应地，ios/rime/cmake/FindBoost.cmake 把 Boost_INCLUDE_DIRS 指向 build 目录。

set(BOOST_VERSION 1.89.0)
set(BOOST_ARCHIVE_NAME "boost-${BOOST_VERSION}-cmake.tar.xz")
set(BOOST_ARCHIVE_URL
    "https://github.com/boostorg/boost/releases/download/boost-${BOOST_VERSION}/${BOOST_ARCHIVE_NAME}")
set(BOOST_ARCHIVE_SHA256
    67acec02d0d118b5de9eb441f5fb707b3a1cdd884be00ca24b9a73c995511f74)

set(BOOST_DOWNLOAD_DIR "${CMAKE_BINARY_DIR}/boost-download")
set(BOOST_ARCHIVE_PATH "${BOOST_DOWNLOAD_DIR}/${BOOST_ARCHIVE_NAME}")
set(BOOST_SOURCE_DIR "${CMAKE_BINARY_DIR}/boost")
set(BOOST_BINARY_DIR "${CMAKE_BINARY_DIR}/boost-build")

file(MAKE_DIRECTORY "${BOOST_DOWNLOAD_DIR}")

if(NOT EXISTS "${BOOST_ARCHIVE_PATH}")
  message(STATUS "Downloading Boost ${BOOST_VERSION} ......")
  # 先写 .part 再重命名：file(DOWNLOAD) 的 EXPECTED_HASH 不匹配时会直接
  # FATAL_ERROR，若直接写目标文件会留下一个“存在但损坏”的压缩包，
  # 导致下次 configure 跳过下载、在解压阶段才报错。
  set(_boost_partial "${BOOST_ARCHIVE_PATH}.part")
  file(REMOVE "${_boost_partial}")
  file(
    DOWNLOAD "${BOOST_ARCHIVE_URL}" "${_boost_partial}"
    EXPECTED_HASH SHA256=${BOOST_ARCHIVE_SHA256}
    TLS_VERIFY ON
    SHOW_PROGRESS
    STATUS _boost_download_status)
  list(GET _boost_download_status 0 _boost_download_code)
  if(NOT _boost_download_code EQUAL 0)
    list(GET _boost_download_status 1 _boost_download_message)
    file(REMOVE "${_boost_partial}")
    message(FATAL_ERROR "Boost 下载失败: ${_boost_download_message}")
  endif()
  file(RENAME "${_boost_partial}" "${BOOST_ARCHIVE_PATH}")
endif()

if(NOT EXISTS "${BOOST_SOURCE_DIR}/CMakeLists.txt")
  message(STATUS "Extracting Boost ${BOOST_VERSION} ......")
  file(ARCHIVE_EXTRACT INPUT "${BOOST_ARCHIVE_PATH}" DESTINATION "${BOOST_DOWNLOAD_DIR}")
  if(NOT EXISTS "${BOOST_DOWNLOAD_DIR}/boost-${BOOST_VERSION}")
    message(FATAL_ERROR "Boost 解压后未找到 boost-${BOOST_VERSION} 目录")
  endif()
  file(RENAME "${BOOST_DOWNLOAD_DIR}/boost-${BOOST_VERSION}" "${BOOST_SOURCE_DIR}")
endif()

# 与 Android 完全一致的组件集合
set(BOOST_INCLUDE_LIBRARIES
    algorithm
    crc
    dll
    interprocess
    range
    regex
    scope_exit
    signals2
    utility
    uuid)

# Boost 源码包必须在 add_subdirectory 之前拿到 BOOST_INCLUDE_LIBRARIES
add_subdirectory("${BOOST_SOURCE_DIR}" "${BOOST_BINARY_DIR}" EXCLUDE_FROM_ALL)
