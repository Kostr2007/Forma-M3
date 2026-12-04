cmake_minimum_required(VERSION 3.21)
project(FormaCatalogTest LANGUAGES CXX)

find_package(Qt6 6.7 REQUIRED COMPONENTS Core)
qt_standard_project_setup()

set(launcher_dir "${CMAKE_CURRENT_LIST_DIR}/../../launcher")
qt_add_executable(catalog-test test.cpp "${launcher_dir}/catalog.cpp" "${launcher_dir}/catalog.h")
target_include_directories(catalog-test PRIVATE "${launcher_dir}")
target_link_libraries(catalog-test PRIVATE Qt6::Core)
file(GLOB bundled_fixtures CONFIGURE_DEPENDS "${launcher_dir}/fixtures/*.desktop")
qt_add_resources(catalog-test "test_fixture" PREFIX "/catalog-fixture"
    BASE "${launcher_dir}/fixtures" FILES ${bundled_fixtures})

enable_testing()
add_test(NAME catalog-core COMMAND catalog-test)
set_tests_properties(catalog-core PROPERTIES TIMEOUT 20)
install(TARGETS catalog-test RUNTIME DESTINATION bin)
