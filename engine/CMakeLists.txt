# llama.cpp, with only the parts that Sanad uses.
cmake_minimum_required(VERSION 3.21)
project(sanad-engine C CXX)

foreach(off BUILD_SHARED_LIBS LLAMA_BUILD_TESTS LLAMA_BUILD_EXAMPLES LLAMA_BUILD_APP LLAMA_BUILD_UI LLAMA_USE_PREBUILT_UI
        LLAMA_OPENSSL LLAMA_TOOLS_INSTALL GGML_NATIVE GGML_BLAS GGML_OPENMP GGML_LLAMAFILE)
    set(${off} OFF CACHE BOOL "" FORCE)
endforeach()
foreach(on LLAMA_BUILD_COMMON LLAMA_BUILD_TOOLS LLAMA_BUILD_SERVER GGML_METAL_EMBED_LIBRARY)
    set(${on} ON CACHE BOOL "" FORCE)
endforeach()

add_subdirectory(${LLAMA} llama EXCLUDE_FROM_ALL)
add_executable(sanad-engine main.cpp)
target_compile_features(sanad-engine PRIVATE cxx_std_17)
target_link_libraries(sanad-engine PRIVATE llama-server-impl)
if(APPLE)
    target_link_options(sanad-engine PRIVATE -Wl,-dead_strip)
else()
    target_link_options(sanad-engine PRIVATE -static-libstdc++ -static-libgcc -Wl,--gc-sections)
endif()
