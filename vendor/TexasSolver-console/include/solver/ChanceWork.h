#pragma once
#include "tools/SuiOptions.h"
#include <omp.h>

namespace sui {
// Each worker writes a distinct card slot. Parents still sum those slots in
// deck order. A second deal stays on the worker that owns the turn subtree.
template <typename F> void forEachCard(int count, F visit) {
  if (!options.balance) {
#pragma omp parallel for schedule(static)
    for (int i = 0; i < count; ++i)
      visit(i);
  } else if (omp_in_parallel() || omp_get_max_threads() == 1) {
    for (int i = 0; i < count; ++i)
      visit(i);
  } else {
#pragma omp parallel for schedule(dynamic, 1)
    for (int i = 0; i < count; ++i)
      visit(i);
  }
}
} // namespace sui
