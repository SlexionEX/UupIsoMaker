cmake_minimum_required(VERSION 3.16)

project(SlexionUUPBuilder
    VERSION 1.0.0
    DESCRIPTION "Slexion UUP Dump image builder - official Windows ISO, automated"
    LANGUAGES CXX
)

# Qt is located through the standard mechanisms:
#   cmake -DCMAKE_PREFIX_PATH="<qt>/msvc2022_64" ...
# or by setting CMAKE_PREFIX_PATH / QT_ROOT_DIR in the environment.
# No machine-specific path is baked in, so the project builds anywhere.
if(WIN32 AND NOT DEFINED CMAKE_PREFIX_PATH AND DEFINED ENV{QT_ROOT_DIR})
    set(CMAKE_PREFIX_PATH "$ENV{QT_ROOT_DIR}" CACHE PATH "Qt 6 kit" FORCE)
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
endif()

if(MSVC)
    add_compile_options(/utf-8 /W3 /Zc:__cplusplus)
    add_compile_definitions(_CRT_SECURE_NO_WARNINGS UNICODE _UNICODE NOMINMAX)
endif()

find_package(Qt6 REQUIRED COMPONENTS Widgets Network)

set(UUPBUILDER_SOURCES
    src/main.cpp
    src/MainWindow.cpp
    src/UupApi.cpp
    src/BuildWorker.cpp
    src/ZipHelper.cpp
)

# src/app.rc pulls in <windows.h> and embeds app.manifest as RT_MANIFEST id 1.
# CMake only understands .rc on Windows generators; elsewhere it would hand the
# file to the C++ compiler as an ordinary translation unit, which fails on the
# #include <windows.h>. Keep it Windows-only.
if(WIN32)
    list(APPEND UUPBUILDER_SOURCES src/app.rc)
    add_executable(SlexionUUPBuilder WIN32 ${UUPBUILDER_SOURCES})
else()
    add_executable(SlexionUUPBuilder ${UUPBUILDER_SOURCES})
endif()

target_include_directories(SlexionUUPBuilder PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(SlexionUUPBuilder PRIVATE Qt6::Widgets Qt6::Network)

if(MSVC)
    # src/app.rc already embeds src/app.manifest as RT_MANIFEST id 1 (that is
    # where the requireAdministrator / DPI awareness settings come from).
    # CMake would otherwise let the linker generate a second manifest under the
    # same id, and the link dies with:
    #     CVTRES : fatal error CVT1100: 资源重复。类型: MANIFEST，名称: 1
    target_link_options(SlexionUUPBuilder PRIVATE "/MANIFEST:NO")
endif()

set_target_properties(SlexionUUPBuilder PROPERTIES
    OUTPUT_NAME "SlexionUUPBuilder"
)
if(WIN32)
    set_target_properties(SlexionUUPBuilder PROPERTIES WIN32_EXECUTABLE TRUE)
endif()
