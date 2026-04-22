cmake_minimum_required(VERSION 3.10)
project(vsomeip-publisher)

set(CMAKE_CXX_STANDARD 17)

find_package(vsomeip3 REQUIRED)
find_package(Boost REQUIRED COMPONENTS system thread)

add_executable(vsomeip-publisher src/main.cpp)

target_include_directories(vsomeip-publisher PRIVATE ${VSOMEIP_INCLUDE_DIRS})
target_link_libraries(vsomeip-publisher vsomeip3 Boost::system Boost::thread)
