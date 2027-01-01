# Mobile presentation/input modules for the Android port.
# Standalone today (host tests + NDK cross-compile); will be added to the
# viewer build behind ANDROID conditions once the dependency set exists.
# See ../../ANDROID_PORT_AUDIT.md.
cmake_minimum_required(VERSION 3.22)
project(llmobile CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(llmobile STATIC
    llmobilelayout.cpp
    llmobiletouch.cpp
    llmobilegraphics.cpp
)
target_include_directories(llmobile PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})

option(LLMOBILE_BUILD_TESTS "Build host unit tests" OFF)
if(LLMOBILE_BUILD_TESTS AND NOT ANDROID)
    enable_testing()
    add_executable(test_mobile tests/test_mobile.cpp)
    target_link_libraries(test_mobile PRIVATE llmobile)
    add_test(NAME test_mobile COMMAND test_mobile)
endif()
