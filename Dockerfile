# CalculiX CrunchiX 2.24 (Multi-Solver Edition) with the MUMPS and SPOOLES sparse solvers.
# Builds natively on x86_64 and ARM64.
#
#   docker build -t ccx-mumps .

# ---------------------------------------------------------------- build stage
FROM ubuntu:24.04 AS build

# Release tag (or branch) of carlomontec/CalculiX-CrunchiX-MultiSolver.
ARG CCX_REF=v2.24-multisolver-0.2
# ON = tune for this machine's CPU. The image may then not run on other CPUs.
ARG CCX_NATIVE=OFF

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential gfortran cmake ninja-build pkg-config git ca-certificates \
        libmumps-seq-dev libspooles-dev libopenblas-pthread-dev liblapack-dev libarpack2-dev \
    && rm -rf /var/lib/apt/lists/*

RUN git clone --depth 1 --branch "$CCX_REF" \
        https://github.com/carlomontec/CalculiX-CrunchiX-MultiSolver.git /src

# MUMPS is the default and SPOOLES an alternative. SPOOLES uses one thread: with more,
# its results can change from run to run. It is linked statically, because Ubuntu's shared
# library needs OpenMPI, which on x86_64 brings 300 MB of GPU libraries.
RUN cmake -S /src -B /build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCCX_USE_MUMPS=ON \
        -DCCX_USE_SPOOLES=ON \
        -DCCX_SPOOLES_MT=OFF \
        -DSPOOLES_LIB="$(gcc -print-file-name=libspooles.a)" \
        -DCCX_USE_PARDISO=OFF \
        -DCCX_BLAS=OPENBLAS \
        -DCCX_NATIVE="$CCX_NATIVE" \
    && cmake --build /build --parallel \
    && install -D -s /build/CalculiX /out/bin/ccx \
    && install -D -m 644 /src/LICENSE /out/share/doc/ccx/LICENSE \
    && git -C /src log -1 --format="%H ($CCX_REF)" > /out/share/doc/ccx/SOURCE_COMMIT

# ------------------------------------------------ abq2ccx (Abaqus converter)
# A stage of its own, so that changing its version does not recompile CalculiX.
FROM ubuntu:24.04 AS abq2ccx

ARG ABQ2CCX_VERSION=1.8.1

RUN apt-get update && apt-get install -y --no-install-recommends \
        python3-pip ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir --no-deps --break-system-packages --root /out \
        "abq2ccx==$ABQ2CCX_VERSION"

# -------------------------------------------------------------- runtime stage
FROM ubuntu:24.04

LABEL org.opencontainers.image.title="ccx-mumps" \
      org.opencontainers.image.description="CalculiX CrunchiX with the MUMPS and SPOOLES solvers, and abq2ccx" \
      org.opencontainers.image.source="https://github.com/carlomontec/CalculiX-CrunchiX-MultiSolver" \
      org.opencontainers.image.licenses="GPL-2.0"

RUN apt-get update && apt-get install -y --no-install-recommends \
        libmumps-seq-5.6t64 libopenblas0-pthread liblapack3 libarpack2t64 \
        libgfortran5 libgomp1 \
        python3-minimal libpython3-stdlib ca-certificates tini \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /out/ /usr/local/
COPY --from=abq2ccx /out/usr/local/ /usr/local/
COPY docker/ccx-job docker/frd2html docker/frd2paraview /usr/local/bin/
COPY examples/cantilever.inp /usr/local/share/doc/ccx/

# Solve a small model with both solvers. Fails the build if a library is missing.
RUN chmod 755 /usr/local/bin/ccx-job /usr/local/bin/frd2* && abq2ccx --version \
    && cd "$(mktemp -d)" && cp /usr/local/share/doc/ccx/cantilever.inp . \
    && ccx cantilever | tee log \
    && grep -q "MUMPS solver" log && grep -q "Job finished" log \
    && sed 's/^\*STATIC/*STATIC, SOLVER=SPOOLES/' cantilever.inp > spooles.inp \
    && ccx spooles | tee log \
    && grep -qi "spooles solver" log && grep -q "Job finished" log \
    && frd2paraview cantilever.frd \
    && echo '<title>ccxview</title><script>var Module={}</script>' > viewer.html \
    && frd2html viewer.html cantilever.frd

# Show solver output as it is produced instead of in large blocks.
ENV GFORTRAN_UNBUFFERED_PRECONNECTED=y PYTHONUNBUFFERED=1

USER 1000:1000
WORKDIR /work

# tini forwards Ctrl-C and "docker stop" to the solver.
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["ccx", "-v"]
