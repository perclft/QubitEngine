cmake_minimum_required(VERSION 3.15)
project(QubitEngine)

set(CMAKE_CXX_STANDARD 20)

if(WIN32)
    add_compile_definitions(NOMINMAX WIN32_LEAN_AND_MEAN)
endif()

# --- Auth Skip (Testing Only) ---
# This compile-time flag controls whether the QUBIT_ENGINE_SKIP_AUTH env var
# bypass is available. Must be OFF for production builds.
option(ENABLE_SKIP_AUTH "Enable auth skip via QUBIT_ENGINE_SKIP_AUTH env var (testing only)" ON)
if(ENABLE_SKIP_AUTH)
    add_compile_definitions(ENABLE_SKIP_AUTH)
    message(WARNING "ENABLE_SKIP_AUTH is ON — auth bypass is available. Do NOT use in production!")
endif()

# --- CMake Modules ---
list(APPEND CMAKE_MODULE_PATH "${CMAKE_SOURCE_DIR}/cmake")
list(APPEND CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/deps/install")

find_package(gRPC CONFIG REQUIRED)
find_package(Protobuf REQUIRED)
find_package(OpenSSL REQUIRED)
find_package(Threads REQUIRED)

# --- Build Output ---
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_SOURCE_DIR}/../bin)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_SOURCE_DIR}/../bin)

# Hotfix for Abseil headers missing from Protobuf/gRPC include paths on macOS Homebrew
# include_directories(/opt/homebrew/include)

option(MPI_ENABLED "Enable MPI Distributed Computing" OFF)
if(MPI_ENABLED)
    find_package(MPI REQUIRED)
    if(MPI_FOUND)
        add_compile_definitions(MPI_ENABLED)
        include_directories(${MPI_CXX_INCLUDE_PATH})
        link_libraries(${MPI_CXX_LIBRARIES})
    endif()
endif()

# --- OpenMP (Multi-threading) ---
option(ENABLE_OPENMP "Enable OpenMP Multi-threading" ON)
if(ENABLE_OPENMP)
    if(APPLE)
        # On macOS, Homebrew libomp is not in the system path.
        # We try to find it using 'brew --prefix libomp'
        execute_process(COMMAND brew --prefix libomp
                        OUTPUT_VARIABLE LIBOMP_PREFIX
                        OUTPUT_STRIP_TRAILING_WHITESPACE
                        ERROR_QUIET)
        if(NOT LIBOMP_PREFIX)
            set(LIBOMP_PREFIX "/opt/homebrew/opt/libomp") # Fallback to Apple Silicon default
        endif()

        set(OpenMP_C_FLAGS "-Xpreprocessor -fopenmp -I${LIBOMP_PREFIX}/include")
        set(OpenMP_CXX_FLAGS "-Xpreprocessor -fopenmp -I${LIBOMP_PREFIX}/include")
        set(OpenMP_C_LIB_NAMES omp)
        set(OpenMP_CXX_LIB_NAMES omp)
        set(OpenMP_omp_LIBRARY ${LIBOMP_PREFIX}/lib/libomp.dylib)
    endif()
    find_package(OpenMP)
    if(OpenMP_CXX_FOUND)
        message(STATUS "OpenMP found. Multi-threading enabled.")
        set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} ${OpenMP_CXX_FLAGS}")
    else()
        message(STATUS "OpenMP not found. Multi-threading disabled.")
    endif()
endif()

# --- Hardware Acceleration (AVX2 / NEON) ---
option(ENABLE_HW_ACCEL "Enable Hardware Acceleration (AVX2/NEON)" ON)
if(ENABLE_HW_ACCEL)
    if(MSVC)
         # Windows (MSVC)
        add_compile_options($<$<COMPILE_LANGUAGE:CXX>:/utf-8>)
        cmake_host_system_information(RESULT HOST_ARCH QUERY OS_PLATFORM)
        if(${HOST_ARCH} MATCHES "AMD64" OR ${CMAKE_SYSTEM_PROCESSOR} MATCHES "AMD64")
             message(STATUS "Enabling AVX2 instructions for MSVC")
             # Use generator expression to avoid passing this to nvcc
             set(HW_ACCEL_FLAGS $<$<COMPILE_LANGUAGE:CXX>:/arch:AVX2>)
        else()
             message(STATUS "Not x64, skipping AVX2 for MSVC")
        endif()
    else()
        # Linux/Mac (GCC/Clang)
        if(${CMAKE_SYSTEM_PROCESSOR} MATCHES "x86_64" OR ${CMAKE_SYSTEM_PROCESSOR} MATCHES "amd64")
            message(STATUS "Enabling AVX2 instructions for GCC/Clang")
            set(HW_ACCEL_FLAGS $<$<COMPILE_LANGUAGE:CXX>:-mavx2> $<$<COMPILE_LANGUAGE:CXX>:-mfma>)
        elseif(${CMAKE_SYSTEM_PROCESSOR} MATCHES "arm64" OR ${CMAKE_SYSTEM_PROCESSOR} MATCHES "aarch64")
            message(STATUS "Enabling NEON instructions for ARM64")
        endif()
    endif()
endif()

option(ENABLE_PROMETHEUS "Enable Prometheus Metrics" ON)
if(ENABLE_PROMETHEUS)
    find_package(prometheus-cpp CONFIG)
    if(NOT prometheus-cpp_FOUND)
        message(WARNING "prometheus-cpp not found. Disabling metrics.")
        set(ENABLE_PROMETHEUS OFF)
    endif()
endif()
find_package(pybind11 CONFIG REQUIRED)
find_package(gflags CONFIG REQUIRED)
find_package(glog CONFIG REQUIRED)
find_package(fmt CONFIG REQUIRED)
find_package(spdlog CONFIG REQUIRED)
find_package(Eigen3 CONFIG REQUIRED)
find_package(redis++ CONFIG REQUIRED)
find_package(hiredis CONFIG REQUIRED)
find_package(nlohmann_json CONFIG REQUIRED)
# jwt-cpp is a header-only library used for authentication
find_package(jwt-cpp CONFIG REQUIRED)

if(TARGET redis++::redis++)
    set(REDIS_LIB redis++::redis++)
elseif(TARGET redis++::redis++_static)
    set(REDIS_LIB redis++::redis++_static)
else()
    set(REDIS_LIB redis++)
endif()

if(TARGET hiredis::hiredis)
    set(HIREDIS_LIB hiredis::hiredis)
elseif(TARGET hiredis::hiredis_static)
    set(HIREDIS_LIB hiredis::hiredis_static)
else()
    set(HIREDIS_LIB hiredis)
endif()

# --- GPU Acceleration (CUDA) ---
option(ENABLE_CUDA "Enable CUDA GPU Acceleration" OFF)

if(ENABLE_CUDA)
    set(ENV{CUDA_PATH_V13_3} "C:/Program Files/NVIDIA GPU Computing Toolkit/CUDA/v13.3/")
    set(ENV{CudaToolkitDir} "C:/Program Files/NVIDIA GPU Computing Toolkit/CUDA/v13.3/")
    set(ENV{CUDA_PATH} "C:/Program Files/NVIDIA GPU Computing Toolkit/CUDA/v13.3/")
    find_package(CUDAToolkit REQUIRED)
    enable_language(CUDA)
    add_compile_definitions(ENABLE_CUDA)
    message(STATUS "CUDA Detected. GPU Acceleration Enabled.")
endif()

# --- Metal (MacOS) ---
option(ENABLE_METAL "Enable Metal GPU backend on Apple platforms" ON)
if(APPLE AND ENABLE_METAL)
    enable_language(OBJCXX)
    find_library(METAL_LIB Metal REQUIRED)
    find_library(FOUNDATION_LIB Foundation REQUIRED)
    
    execute_process(COMMAND xcrun -sdk macosx metal --version
                    RESULT_VARIABLE METAL_TOOLCHAIN_RES
                    OUTPUT_QUIET ERROR_QUIET)
    if(NOT METAL_TOOLCHAIN_RES EQUAL 0)
        set(SKIP_METAL_SHADERS_DEFAULT ON)
    else()
        set(SKIP_METAL_SHADERS_DEFAULT OFF)
    endif()
    option(SKIP_METAL_SHADERS "Skip Metal shader compilation (use precompiled or fallback)" ${SKIP_METAL_SHADERS_DEFAULT})
    
    if(NOT SKIP_METAL_SHADERS)
        # Metal Shader Compilation
        set(METAL_SRC ${CMAKE_CURRENT_SOURCE_DIR}/src/kernels/metal/gate_kernels.metal)
        set(METAL_LIB_OUT ${CMAKE_CURRENT_BINARY_DIR}/default.metallib)
        
        add_custom_command(
            OUTPUT ${METAL_LIB_OUT}
            COMMAND xcrun -sdk macosx metal -c ${METAL_SRC} -o ${CMAKE_CURRENT_BINARY_DIR}/shaders.air
            COMMAND xcrun -sdk macosx metallib ${CMAKE_CURRENT_BINARY_DIR}/shaders.air -o ${METAL_LIB_OUT}
            DEPENDS ${METAL_SRC}
            COMMENT "Compiling Metal Shaders"
        )
        add_custom_target(CompileMetal ALL DEPENDS ${METAL_LIB_OUT})
    else()
        message(STATUS "Skipping Metal shader compilation (SKIP_METAL_SHADERS=ON)")
    endif()
    
    add_compile_definitions(ENABLE_METAL)
    set(METAL_SOURCES src/backends/metal/MetalContext.mm src/backends/MetalBackend.mm)
    set_source_files_properties(${METAL_SOURCES} PROPERTIES COMPILE_FLAGS "-fobjc-arc")
else()
    set(METAL_SOURCES "")
    set(METAL_LIB "")
    set(FOUNDATION_LIB "")
endif()

# --- Protobuf / gRPC Code Generation ---
set(PROTO_FILE ${CMAKE_CURRENT_SOURCE_DIR}/../api/proto/quantum.proto)

set(GENERATED_DIR ${CMAKE_CURRENT_BINARY_DIR}/generated)
file(MAKE_DIRECTORY ${GENERATED_DIR})

# Removed redundant protobuf_generate_cpp as grpc_generate_cpp now handles both
set(PROTO_SRC_GENERATED_CPP "")
set(PROTO_HDR_GENERATED_CPP "")


function(grpc_generate_cpp srcs hdrs)
    cmake_parse_arguments(grpc "" "OUTPUT_DIRECTORY;IMPORT_DIRS" "" ${ARGN})
    set(_proto_files "${grpc_UNPARSED_ARGUMENTS}")
    if(NOT _proto_files)
        message(SEND_ERROR "Error: grpc_generate_cpp() called without any proto files")
        return()
    endif()

    if(grpc_OUTPUT_DIRECTORY)
        set(_g_output_dir "${grpc_OUTPUT_DIRECTORY}")
    else()
        set(_g_output_dir "${CMAKE_CURRENT_BINARY_DIR}")
    endif()

    set(_g_import_dirs)
    if(grpc_IMPORT_DIRS)
        get_filename_component(_abs_import "${grpc_IMPORT_DIRS}" REALPATH)
        list(APPEND _g_import_dirs "-I${_abs_import}")
    else()
        list(APPEND _g_import_dirs "-I${CMAKE_CURRENT_SOURCE_DIR}")
    endif()

    set(${srcs})
    set(${hdrs})
    
    if(TARGET gRPC::grpc_cpp_plugin)
        get_target_property(gRPC_CPP_PLUGIN_EXECUTABLE gRPC::grpc_cpp_plugin IMPORTED_LOCATION_RELEASE)
        if(NOT gRPC_CPP_PLUGIN_EXECUTABLE)
            get_target_property(gRPC_CPP_PLUGIN_EXECUTABLE gRPC::grpc_cpp_plugin IMPORTED_LOCATION)
        endif()
    endif()

    if(NOT gRPC_CPP_PLUGIN_EXECUTABLE)
        find_program(gRPC_CPP_PLUGIN_EXECUTABLE grpc_cpp_plugin DOC "gRPC C++ plugin")
    endif()

    if(NOT gRPC_CPP_PLUGIN_EXECUTABLE)
         message(FATAL_ERROR "Could not locate gRPC::grpc_cpp_plugin executable")
    endif()

    foreach(fil ${_proto_files})
        get_filename_component(abs_fil ${fil} REALPATH)
        get_filename_component(fil_we ${fil} NAME_WE)

        list(APPEND ${srcs} "${_g_output_dir}/${fil_we}.pb.cc")
        list(APPEND ${hdrs} "${_g_output_dir}/${fil_we}.pb.h")
        list(APPEND ${srcs} "${_g_output_dir}/${fil_we}.grpc.pb.cc")
        list(APPEND ${hdrs} "${_g_output_dir}/${fil_we}.grpc.pb.h")

        add_custom_command(
            OUTPUT "${_g_output_dir}/${fil_we}.pb.cc"
                   "${_g_output_dir}/${fil_we}.pb.h"
                   "${_g_output_dir}/${fil_we}.grpc.pb.cc"
                   "${_g_output_dir}/${fil_we}.grpc.pb.h"
            COMMAND protobuf::protoc
            ARGS --cpp_out=dllexport_decl=QUBIT_ENGINE_PROTO_EXPORT:${_g_output_dir}
                 --grpc_out=${_g_output_dir}
                 --plugin=protoc-gen-grpc=${gRPC_CPP_PLUGIN_EXECUTABLE}
                 ${_g_import_dirs}
                 ${abs_fil}
            DEPENDS "${abs_fil}" protobuf::protoc gRPC::grpc_cpp_plugin
            COMMENT "Running gRPC C++ compiler on ${fil} (Import: ${_g_import_dirs})"
            VERBATIM )
    endforeach()

    set_source_files_properties(${${srcs}} ${${hdrs}} PROPERTIES GENERATED TRUE)
    set(${srcs} ${${srcs}} PARENT_SCOPE)
    set(${hdrs} ${${hdrs}} PARENT_SCOPE)
endfunction()

grpc_generate_cpp(GRPC_SRC_GENERATED_CPP GRPC_HDR_GENERATED_CPP
    ${PROTO_FILE}
    IMPORT_DIRS ${CMAKE_CURRENT_SOURCE_DIR}/../api/proto
    OUTPUT_DIRECTORY ${GENERATED_DIR}
)

# --- Proto Library ---
add_library(qubit_engine_proto STATIC
    ${GRPC_SRC_GENERATED_CPP}
    ${GRPC_HDR_GENERATED_CPP}
)

include(GenerateExportHeader)
generate_export_header(qubit_engine_proto
    EXPORT_MACRO_NAME QUBIT_ENGINE_PROTO_EXPORT
    EXPORT_FILE_NAME ${CMAKE_CURRENT_BINARY_DIR}/qubit_engine_proto_export.h
)

target_link_libraries(qubit_engine_proto 
    PUBLIC 
        gRPC::grpc++ 
        protobuf::libprotobuf
)
target_include_directories(qubit_engine_proto PUBLIC ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
target_compile_options(qubit_engine_proto PUBLIC
    $<$<AND:$<CXX_COMPILER_ID:MSVC>,$<COMPILE_LANGUAGE:CXX>>:/FIqubit_engine_proto_export.h>
    $<$<AND:$<NOT:$<CXX_COMPILER_ID:MSVC>>,$<COMPILE_LANGUAGE:CXX>>:-include>
    $<$<AND:$<NOT:$<CXX_COMPILER_ID:MSVC>>,$<COMPILE_LANGUAGE:CXX>>:qubit_engine_proto_export.h>
)
set_target_properties(qubit_engine_proto PROPERTIES POSITION_INDEPENDENT_CODE ON WINDOWS_EXPORT_ALL_SYMBOLS ON)

# --- GPU Sources ---
set(GPU_SOURCES "")
if(ENABLE_CUDA AND CMAKE_CUDA_COMPILER)
    list(APPEND GPU_SOURCES src/kernels/gate_kernels.cu)
    list(APPEND GPU_SOURCES src/kernels/expectation_kernels.cu)
    list(APPEND GPU_SOURCES src/kernels/fused_kernel.cu)
    list(APPEND GPU_SOURCES src/backends/CudaBackend.cpp)
endif()

# =================================================================
# Core Library — shared across all targets to eliminate duplication
# =================================================================
add_library(qubit_engine_core STATIC
    src/HardwareConfig.cpp
    src/QuantumRegister.cpp
    src/ConfigManager.cpp
    src/BackendFactory.cpp
    src/backends/CpuBackend.cpp
    src/backends/MPSBackend.cpp
    src/backends/StabilizerBackend.cpp
    src/backends/CloudBackend.cpp

    src/transpiler/Router.cpp
    src/parser/QASMParser.cpp
    src/CircuitOptimizer.cpp
    src/QuantumDifferentiator.cpp
    src/QuantumJIT.cpp
    src/OpenQASM.cpp
    src/ipc/SharedMemory.cpp
    src/QuantumMetrics.cpp
    src/NoiseModel.cpp
    src/qec/MWPMDecoder.cpp
    src/qec/UnionFindDecoder.cpp
    src/qec/ColorCode.cpp
    src/qec/SurfaceCode.cpp
    src/auth/AuthInterceptor.cpp
    src/services/CircuitService.cpp
    src/services/VQEService.cpp
    src/services/TopologyService.cpp
    src/workers/JobExecutor.cpp
    src/workers/WorkerPool.cpp
    src/mpi/MpiCoordinator.cpp
    ${METAL_SOURCES}
    ${GPU_SOURCES}
)

include(GenerateExportHeader)
generate_export_header(qubit_engine_core
    BASE_NAME qubit_engine
    EXPORT_MACRO_NAME QUBIT_ENGINE_EXPORT
    EXPORT_FILE_NAME ${CMAKE_CURRENT_BINARY_DIR}/qubit_engine_export.h
)

target_include_directories(qubit_engine_core PUBLIC src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
set_target_properties(qubit_engine_core PROPERTIES 
    POSITION_INDEPENDENT_CODE ON
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN 1
)

if(NOT MSVC AND NOT APPLE)
    target_link_options(qubit_engine_core PRIVATE "-Wl,-Bsymbolic-functions")
    target_compile_options(qubit_engine_core PRIVATE "-fno-semantic-interposition")
endif()

if(HW_ACCEL_FLAGS)
    target_compile_options(qubit_engine_core PRIVATE ${HW_ACCEL_FLAGS})
endif()

target_link_libraries(qubit_engine_core PUBLIC qubit_engine_proto)


# Platform-specific link libraries for core
if(APPLE AND ENABLE_METAL)
    target_link_libraries(qubit_engine_core PUBLIC ${METAL_LIB} ${FOUNDATION_LIB})
endif()

if(ENABLE_CUDA AND CMAKE_CUDA_COMPILER)
    if(NOT WIN32)
        find_package(nccl REQUIRED)
        target_link_libraries(qubit_engine_core PUBLIC CUDA::cudart nccl::nccl)
        target_compile_definitions(qubit_engine_core PUBLIC ENABLE_NCCL)
    else()
        target_link_libraries(qubit_engine_core PUBLIC CUDA::cudart)
    endif()
endif()

if(MPI_FOUND)
    target_link_libraries(qubit_engine_core PUBLIC MPI::MPI_CXX)
endif()

if(OpenMP_CXX_FOUND)
    target_link_libraries(qubit_engine_core PUBLIC OpenMP::OpenMP_CXX)
endif()

target_link_libraries(qubit_engine_core PUBLIC Threads::Threads)
target_link_libraries(qubit_engine_core PUBLIC Eigen3::Eigen)
target_link_libraries(qubit_engine_core PUBLIC nlohmann_json::nlohmann_json)

target_link_libraries(qubit_engine_core
    PUBLIC
        gRPC::grpc++
        gRPC::grpc
        gRPC::gpr
        spdlog::spdlog
        fmt::fmt
        ${REDIS_LIB}
        ${HIREDIS_LIB}
        $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::pull>
        $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::core>
)

# =================================================================
# Main Executable
# =================================================================
add_executable(qubit_engine
    src/ServiceImpl.cpp
    src/main.cpp
)

target_include_directories(qubit_engine PUBLIC
    src
    ${GENERATED_DIR} 
    ${CMAKE_CURRENT_BINARY_DIR}
)

target_link_libraries(qubit_engine
    PRIVATE
    qubit_engine_core
    qubit_engine_proto
    gRPC::grpc++
    gRPC::grpc
    gRPC::gpr
    gRPC::grpc++_reflection
    gflags
    glog::glog 
    OpenSSL::SSL
    OpenSSL::Crypto
    $<$<BOOL:${UNIX}>:dl>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::pull>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::core>
    spdlog::spdlog
    jwt-cpp::jwt-cpp
)

# =================================================================
# Python Bindings
# =================================================================
# pybind11 3 links pybind11::lto (-flto=auto -fno-fat-lto-objects) into this
# module unless CMAKE_INTERPROCEDURAL_OPTIMIZATION is already set.
# qubit_engine_core is a non-LTO static archive. On GCC that mix fails with
# undefined std::__cxx11::basic_string::substr (libstdc++ extern templates
# pulled in by AuthInterceptor / jwt-cpp). Coverage builds also cannot use
# -fno-fat-lto-objects. Define the variable so pybind11 skips its LTO target.
set(CMAKE_INTERPROCEDURAL_OPTIMIZATION OFF)
pybind11_add_module(qubit_engine_module MODULE
    src/python_bindings.cpp
)
unset(CMAKE_INTERPROCEDURAL_OPTIMIZATION)
set_target_properties(qubit_engine_module PROPERTIES OUTPUT_NAME "core")

target_include_directories(qubit_engine_module PRIVATE src ${GENERATED_DIR})
target_link_libraries(qubit_engine_module PRIVATE 
    qubit_engine_core
    qubit_engine_proto
)


# =================================================================
# Testing
# =================================================================
enable_testing()
find_package(GTest CONFIG REQUIRED)
find_package(rapidcheck CONFIG REQUIRED)

add_executable(tests
    tests/QuantumTests.cpp
    tests/ServiceTests.cpp
    tests/CudaTests.cpp
    tests/JITTests.cpp
    tests/OpenQASMTests.cpp
    tests/DifferentiatorTests.cpp
    tests/OptimizerTests.cpp
    tests/CircuitOptimizerTests.cpp
    tests/AdjointTests.cpp
    tests/CpuBackendTests.cpp

    tests/MPSBackendTests.cpp
    tests/StabilizerBackendTests.cpp
    tests/SecurityIntegrationTests.cpp
    tests/WorkerStressTests.cpp
    tests/MetalBackendTests.cpp
    tests/NoiseModelTests.cpp
    tests/JITPropertyTests.cpp
    tests/QECTests.cpp
    tests/NoiseAwareTranspilerTests.cpp
    tests/SharedMemoryTests.cpp
    tests/ServiceBoundaryJITPropertyTests.cpp
)

# Service tests need ServiceImpl sources
target_sources(tests PRIVATE
    src/ServiceImpl.cpp
)

target_include_directories(tests PRIVATE src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(tests PRIVATE
    qubit_engine_core
    GTest::gtest
    GTest::gtest_main
    gRPC::grpc++
    protobuf::libprotobuf
    OpenSSL::SSL
    OpenSSL::Crypto
    $<$<BOOL:${UNIX}>:dl>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::pull>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::core>
    spdlog::spdlog
    ${REDIS_LIB}
    ${HIREDIS_LIB}
    rapidcheck
)

add_test(NAME CoreTests COMMAND tests)

# =================================================================
# Validation Tests
# =================================================================
add_executable(validation_tests
    tests/validation/AlgorithmValidation.cpp
    tests/validation/MirrorCircuitTests.cpp
    tests/validation/CrossSimulatorValidation.cpp
)

target_sources(validation_tests PRIVATE
    src/ServiceImpl.cpp
)

target_include_directories(validation_tests PRIVATE src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(validation_tests PRIVATE
    qubit_engine_core
    GTest::gtest
    GTest::gtest_main
    gRPC::grpc++
    protobuf::libprotobuf
    OpenSSL::SSL
    OpenSSL::Crypto
    $<$<BOOL:${UNIX}>:dl>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::pull>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::core>
    spdlog::spdlog
    ${REDIS_LIB}
    ${HIREDIS_LIB}
    nlohmann_json::nlohmann_json
)

 



# Absolute golden-vector path so ctest (CWD = build/) always finds Qiskit references.
file(TO_CMAKE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/tests/validation/golden" QUBIT_ENGINE_GOLDEN_DIR)
target_compile_definitions(validation_tests PRIVATE
    "QUBIT_ENGINE_GOLDEN_DIR=\"${QUBIT_ENGINE_GOLDEN_DIR}\"")

add_test(NAME ValidationTests COMMAND validation_tests
    WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})

# =================================================================
# Benchmark
# =================================================================
add_executable(benchmark tests/Benchmark.cpp)

target_sources(benchmark PRIVATE
    src/ServiceImpl.cpp
)

target_include_directories(benchmark PRIVATE src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(benchmark PRIVATE
    qubit_engine_core
    gRPC::grpc++
    protobuf::libprotobuf
    OpenSSL::SSL
    OpenSSL::Crypto
    $<$<BOOL:${UNIX}>:dl>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::pull>
    $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::core>
    spdlog::spdlog
    ${REDIS_LIB}
    ${HIREDIS_LIB}
)

add_executable(shm_latency_benchmark tests/SharedMemoryBenchmark.cpp)
target_include_directories(shm_latency_benchmark PRIVATE src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(shm_latency_benchmark PRIVATE
    qubit_engine_core
    gRPC::grpc++
    protobuf::libprotobuf
    OpenSSL::SSL
    OpenSSL::Crypto
    spdlog::spdlog
)

# =================================================================
# MPI Verification Executable
# =================================================================
if(MPI_FOUND)
    add_executable(mpi_test mpi_test.cpp)

    target_sources(mpi_test PRIVATE
    )

    target_include_directories(mpi_test PRIVATE src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
    target_link_libraries(mpi_test PRIVATE
        qubit_engine_core
        gRPC::grpc++
        protobuf::libprotobuf
        OpenSSL::SSL
        OpenSSL::Crypto
        $<$<BOOL:${UNIX}>:dl>
        $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::pull>
        $<$<BOOL:${ENABLE_PROMETHEUS}>:prometheus-cpp::core>
        spdlog::spdlog
    )

    add_executable(mpi_cnot_test tests/MpiGlobalCNOTTests.cpp)
    target_include_directories(mpi_cnot_test PRIVATE src ${GENERATED_DIR} ${CMAKE_CURRENT_BINARY_DIR})
    target_link_libraries(mpi_cnot_test PRIVATE
        qubit_engine_core
        spdlog::spdlog
    )
    add_test(NAME MPIGlobalCNOTTest COMMAND mpi_cnot_test)
endif()

# =================================================================
# Fuzzing
# =================================================================
option(ENABLE_FUZZING "Enable LLVM libFuzzer for OpenQASMParser" OFF)
if(ENABLE_FUZZING)
    message(STATUS "Fuzzing enabled. Building OpenQASMFuzzTest.")
    add_executable(OpenQASMFuzzTest tests/OpenQASMFuzzTest.cpp src/parser/QASMParser.cpp src/OpenQASM.cpp)
    target_include_directories(OpenQASMFuzzTest PRIVATE src)
    target_compile_options(OpenQASMFuzzTest PRIVATE -fprofile-instr-generate -fcoverage-mapping -fsanitize=fuzzer,address,undefined)
    target_link_options(OpenQASMFuzzTest PRIVATE -fsanitize=fuzzer,address,undefined)
    target_link_libraries(OpenQASMFuzzTest PRIVATE
        fmt::fmt
        spdlog::spdlog
    )

    add_executable(JITFuzzTest tests/JITFuzzTest.cpp src/QuantumJIT.cpp)
    target_include_directories(JITFuzzTest PRIVATE src)
    target_compile_options(JITFuzzTest PRIVATE -fprofile-instr-generate -fcoverage-mapping -fsanitize=fuzzer,address,undefined)
    target_link_options(JITFuzzTest PRIVATE -fsanitize=fuzzer,address,undefined)
    target_link_libraries(JITFuzzTest PRIVATE qubit_engine_core)

    add_executable(NoiseModelFuzzTest tests/NoiseModelFuzzTest.cpp src/NoiseModel.cpp)
    target_include_directories(NoiseModelFuzzTest PRIVATE src)
    target_compile_options(NoiseModelFuzzTest PRIVATE -fprofile-instr-generate -fcoverage-mapping -fsanitize=fuzzer,address,undefined)
    target_link_options(NoiseModelFuzzTest PRIVATE -fsanitize=fuzzer,address,undefined)
    target_link_libraries(NoiseModelFuzzTest PRIVATE qubit_engine_core)
endif()
