cmake_minimum_required(VERSION 3.16)
project(hello_remarkable VERSION 0.1 LANGUAGES CXX)

# C++ & Qt
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Qt 6 Quick + Controls (as provided by the ferrari SDK)
find_package(Qt6 6.2 REQUIRED COMPONENTS Quick QuickControls2)
qt_standard_project_setup(REQUIRES 6.2)

# App target
qt_add_executable(hello_remarkable
  main.cpp
)

# QML module (packs Main.qml into the binary)
qt_add_qml_module(hello_remarkable
  URI remarkable_example
  VERSION 1.0
  QML_FILES
    Main.qml
)

target_link_libraries(hello_remarkable
  PRIVATE Qt6::Quick Qt6::QuickControls2
)

# Helpful logs when cross-compiling
if(CMAKE_CROSSCOMPILING)
  message(STATUS "Toolchain file: ${CMAKE_TOOLCHAIN_FILE}")
  message(STATUS "QT_HOST_PATH:   $ENV{QT_HOST_PATH}")
endif()
