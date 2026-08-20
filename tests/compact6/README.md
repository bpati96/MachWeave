# Sixth-order compact derivative prototype

This directory contains a standalone verification test for the periodic,
tridiagonal sixth-order compact first derivative commonly associated with
Lele's compact finite-difference formulation.

The interior relation is

```text
(1/3) f'_{i-1} + f'_i + (1/3) f'_{i+1}
  = (14/9) (f_{i+1} - f_{i-1}) / (2 h)
  +  (1/9) (f_{i+2} - f_{i-2}) / (4 h).
```

Periodic closure produces a cyclic tridiagonal system. The test solves that
system with a Sherman-Morrison correction, compares against an analytical
derivative, and fails unless the finest-grid observed order is at least 5.8.

Run it independently of MPI and the main solver:

```bash
gfortran -std=f2008 -O2 -Wall -Wextra \
  tests/compact6/compact6_periodic_test.F90 \
  -o /tmp/compact6_periodic_test
/tmp/compact6_periodic_test
```

This is a mathematical reference test, not yet a STREAmS spatial operator.
Non-periodic closures, conservative WENO coupling, MPI-distributed line
solves, and GPU kernels are deliberately outside this first test.
