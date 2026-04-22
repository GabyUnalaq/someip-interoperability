cmake_minimum_required(VERSION 3.20)
project(opensomeip-subscriber CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_executable(opensomeip-subscriber src/main.cpp)

target_include_directories(opensomeip-subscriber PRIVATE
    /usr/local/include/someip
    /usr/local/include/someip/platform/posix
)
target_link_libraries(opensomeip-subscriber
    /usr/local/lib/libopensomeip.a
    pthread
)
