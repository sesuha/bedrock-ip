# Would binary pointers really break an async FIFO?

Every explanation of the asynchronous FIFO says the pointers must cross between
the clocks in Gray code. The usual reason: a binary counter going from 3 to 4
changes three bits at once, the bits arrive at slightly different times, and the
other side may read any mixture of `011` and `100`. So a FIFO with binary
pointers should overflow or hand out rubbish.

This experiment asks a model checker to show it happening. For the flags, it
can't.

## The model

[`gray_experiment.sv`](../formal/gray_experiment/gray_experiment.sv) holds only
the pointer logic of a four-entry FIFO, with two switches:

- **GRAY** picks the code in which pointers cross.
- **SKEW** decides what a synchronizer sees when it samples a pointer at the
  instant the pointer changes. Off, it gets the old value. On, every bit is old or
  new independently, and the solver picks the worst mixture.

The solver also decides when each clock ticks, so every ratio and phase is
covered, and when each side pushes and pops. Three questions are asked:

1. Does the FIFO ever overflow or underflow?
2. If each side subtracts the pointers to get a fill level, is that level safe? The
   reader must never think there is more than there is, nor the writer less.
3. Does the crossing pointer change one bit at a time?

## Results

<!-- experiment:begin -->
| Check | Skew | Binary pointers | Gray pointers |
|---|---|---|---|
| No overflow or underflow | none | passes to depth 20 | passes to depth 20 |
| No overflow or underflow | each bit old or new | passes to depth 20 | passes to depth 20 |
| Computed fill levels are safe | none | passes to depth 20 | passes to depth 20 |
| Computed fill levels are safe | each bit old or new | **fails at step 4** (`a_reader`) | passes to depth 20 |
| Pointer changes one bit at a time | none | **fails at step 3** (`a_one_bit`) | passes to depth 20 |
| Pointer changes one bit at a time | each bit old or new | **fails at step 3** (`a_one_bit`) | passes to depth 20 |
<!-- experiment:end -->

Regenerate with `make experiment`.

## Why the flags survive

The first row pair is the surprise. Even with the worst mixture of bits, the
solver finds no way to overflow or underflow a FIFO with binary pointers within
20 steps. That is a bounded search, not a proof, but there is a reason for it.

Take the reader. It asks one question of the pointer it receives: is it *equal* to
mine? Suppose the write pointer goes from 3 to 4 while the reader, at 3, samples
it and gets 7. Seven isn't three, so the reader sees "not empty". That is true.
The write that made the pointer move has just happened, and by the time the
sample has passed through both synchronizer stages, the data is there.

The reader takes one item and moves to 4. On the same edge the next sample
arrives, taken after the pointer settled: 4. Equal, so empty. The wrong value 7
lasted for one cycle, and in one cycle the reader can move only one step, which
was a legal step.

The opposite mistake is harmless too. If the mixture happens to equal the
reader's own pointer, the reader sees "empty" and waits a cycle.

## Why the level doesn't

Now let the reader compute how many items are waiting: received pointer minus its
own. With the same sample that is 7 - 3 = 4 items, when there is one. Any logic
that acts on the number, such as "start a burst of four once four are waiting",
reads three items that don't exist. The solver finds this in four steps.

In Gray code only one bit differs between neighbours, so a mixture of old and new
is either the old value or the new one. There is no third possibility. The level
may be out of date but it is never invented, and out of date is always safe: the
reader sees too few, the writer too many.

`bedrock_async_fifo` has both levels as outputs, and its proof includes exactly
these two bounds.

## So is binary fine if there is no level?

No. The result holds inside the model's assumptions, and they are generous:

- A sample mixes only two *neighbouring* values. That needs all the pointer's
  bits to arrive within one period of the clock that sends them. With more skew
  than that, a sample can combine three or more values. (Gray code needs a limit
  on skew too, for the same reason.)
- The flags compare for equality and nothing else. The next person to add an
  `almost_full` output breaks the argument without touching the synchronizers.
- Each side moves at most one step per cycle.

The third question is the one worth asking, because it doesn't depend on what the
other side does with the pointer. "At most one bit changes" is a property of the
crossing itself. Binary fails it at once, and Gray passes.

## What simulation says

Nothing. `AFIFO_BINARY` is one of the [planted bugs](bug-injection.md): the real
FIFO with binary pointers. Every simulation test passes with it, at every clock
ratio, because a simulated flip-flop samples all bits of a pointer at the same
instant. The proof catches it, by asserting that the crossing register holds the
Gray code of the pointer.

One bug gets past both: Gray code computed by logic *after* the last register. Its
value is right in every cycle, but in hardware the XOR gates can glitch while they
settle, and the other clock may sample the glitch. That takes a check of the
structure, not the behaviour.
