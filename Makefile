NVCC      ?= nvcc
# compile for the GPU in this machine; override with ARCH=sm_XX elsewhere
ARCH      ?= native
NVCCFLAGS ?= -std=c++17 -O3 --use_fast_math -arch=$(ARCH) -Xcompiler -O3 -Isrc

BIN := build/lastsignal
SRC := $(wildcard src/*.cu src/*.cuh src/*.h)

$(BIN): $(SRC)
	@mkdir -p build
	$(NVCC) $(NVCCFLAGS) src/main.cu -o $@

# the whole film: picture, sound and mux
film: $(BIN)
	./render.sh

clean:
	rm -rf build out

.PHONY: film clean
