<!-- experiment:begin -->
| Check | Skew | Binary pointers | Gray pointers |
|---|---|---|---|
| No overflow or underflow | none | passes to depth 24 | passes to depth 24 |
| No overflow or underflow | each bit old or new | passes to depth 24 | passes to depth 24 |
| Computed fill levels are safe | none | passes to depth 24 | passes to depth 24 |
| Computed fill levels are safe | each bit old or new | **fails at step 4** (`a_reader`) | passes to depth 24 |
| Pointer changes one bit at a time | none | **fails at step 3** (`a_one_bit`) | passes to depth 24 |
| Pointer changes one bit at a time | each bit old or new | **fails at step 3** (`a_one_bit`) | passes to depth 24 |
<!-- experiment:end -->
