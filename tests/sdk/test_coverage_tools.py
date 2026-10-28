"""Collector arithmetic regressions, independent of SDK/device coverage."""
from merge_rust_coverage import merge_branches, merge_lines
from check_coverage import ratio

def test_foreign_export_with_different_test_hash_retains_both_outcomes():
    hits = {}
    # Same exported C name, separate executable mappings: unit test hits the
    # error outcome, real FFI consumer hits success. Neither may overwrite it.
    merge_branches(hits, [[10, 5, 10, 20, 0, 3]])
    merge_branches(hits, [[10, 5, 10, 20, 20, 0]])
    merge_branches(hits, [[10, 5, 10, 20, 0, 0], [20, 5, 20, 20, 0, 0]])
    assert hits == {(10,5,10,20,0):True, (10,5,10,20,1):True,
                    (20,5,20,20,0):False, (20,5,20,20,1):False}
    assert ratio(sum(hits.values()),len(hits))['percent'] == 50

def test_source_line_union_deduplicates_hits_but_retains_uncovered_lines():
    hits = {}
    merge_lines(hits, [(10,0),(11,2),(12,0)])
    merge_lines(hits, [(10,1),(11,0),(13,0)])
    assert hits == {10:True,11:True,12:False,13:False}
    assert ratio(0,0)['percent'] is None  # absence is not a fabricated 100%
