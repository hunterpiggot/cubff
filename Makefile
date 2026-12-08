
MACOS := $(if $(filter Darwin,$(shell uname -s)),1)

ifeq (${MACOS}, 1)
	CUDA := 0
else
	CUDA := 1
endif

PYTHON := 0

# Program length in bytes (E008 room test). 64 is stock CuBFF and builds
# exactly as before, into build/ and bin/main. Any other power of two up to
# 128 builds into build/tN/ and bin/main_tN, so the lengths never mix.
TAPE_SIZE := 64
ifeq (${TAPE_SIZE}, 64)
BUILD := build
MAIN := bin/main
TAPE_FLAGS :=
else
BUILD := build/t${TAPE_SIZE}
MAIN := bin/main_t${TAPE_SIZE}
TAPE_FLAGS := -DCUBFF_TAPE_SIZE=${TAPE_SIZE}
endif

COMMON_FLAGS := -g -std=c++17 -O3 ${TAPE_FLAGS} \
								$(shell pkg-config --cflags libbrotlienc libbrotlicommon) \
								${EXTRA_LDFLAGS}

LINK_FLAGS := $(shell pkg-config --libs libbrotlienc libbrotlicommon)


ifeq (${CUDA}, 1)
CUDA_PATH := $(shell which nvcc | xargs realpath | xargs dirname | xargs dirname)
FLAGS := ${COMMON_FLAGS} -arch sm_75 --compiler-options -Wall,-fPIC \
					--compiler-bindir $(shell which ${CXX}) \
					-I ${CUDA_PATH}/include -L ${CUDA_PATH}/lib
COMPILE_FLAGS := ${FLAGS}
COMPILER := nvcc
else
	FLAGS := ${COMMON_FLAGS} -Wall -fPIC

	ifeq (${MACOS}, 1)
		FLAGS += -Xclang -fopenmp
		LINK_FLAGS += -lomp -undefined dynamic_lookup
	else
		FLAGS += -fopenmp
	endif

	COMPILE_FLAGS := ${FLAGS} -xc++
	COMPILER := ${CXX}
endif

LANGS=$(patsubst %.cu,${BUILD}/%.o,$(wildcard *.cu))

PYEXT=$(shell python3-config --extension-suffix)

ifeq (${PYTHON}, 0)
.PHONY:
all: ${MAIN}
else
all: ${MAIN} bin/cubff${PYEXT}
endif

${MAIN}: ${BUILD}/main.o ${BUILD}/common.o ${LANGS}
	${COMPILER} $^ ${FLAGS} ${LINK_FLAGS} -o $@

${BUILD}/%.o: %.cc common.h common_language.h | ${BUILD}
	${COMPILER} -c ${COMPILE_FLAGS} $< -o $@

${BUILD}/%.o: %.cu common.h common_language.h forth.inc.h bff.inc.h bff_lock.inc.h | ${BUILD}
	${COMPILER} -c ${COMPILE_FLAGS} $< -o $@

build/cubff_py.o: cubff_py.cc common.h
	${COMPILER} -c ${COMPILE_FLAGS} $< -o $@ $(shell python3 -m pybind11 --includes)

bin/cubff${PYEXT}: build/cubff_py.o build/common.o ${LANGS}
	${COMPILER} -shared $^ ${FLAGS} ${LINK_FLAGS} -o $@

${BUILD}:
	mkdir -p $@

.PHONY:
clean:
	rm -rf bin/main bin/main_t* bin/cubff* build/*
