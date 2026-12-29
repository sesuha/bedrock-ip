# bedrock_spi_master

SPI master, 8 bits per word, most significant bit first, all four modes.

Data changes on one SCK edge and is sampled on the other. cpha picks which
comes first; cpol only flips the idle level. So there is one shift engine:
16 half periods per word, each ending in an SCK edge that either shifts or
samples.

SCK is a registered output, never a clock inside the design. miso is sampled
just before the sampling edge leaves, so the slave has half a period, minus
the round trip through the pins, to answer.

## Ports and parameters

```systemverilog
module bedrock_spi_master #(
    parameter int unsigned CLKS_PER_HALF = 4     // clocks per half SCK period
) (
    input  logic       clk,
    input  logic       rst_n,                    // synchronous, active-low
    // Change the mode only while cs_n and s_ready are high and s_valid is low.
    // Changing cpol together with a new word would move SCK as cs_n falls.
    input  logic       cpol,
    input  logic       cpha,

    input  logic       s_valid,
    output logic       s_ready,
    input  logic [7:0] s_data,
    input  logic       s_last,                   // release cs_n after this word

    output logic       rx_valid,                 // high for one cycle per word
    output logic [7:0] rx_data,

    output logic       sck,
    output logic       cs_n,
    output logic       mosi,
    input  logic       miso
);
```

## Timing

Mode 0 with `CLKS_PER_HALF` = 1, sending 0xA6. The first bit goes out as `cs_n` falls, and rising edges sample.

```text
cycle | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  | 8  | 9  | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 | 18 | 19 | 20 |
cs_n  |----|____|____|____|____|____|____|____|____|____|____|____|____|____|____|____|____|____|----|----|----|
sck   |____|____|----|____|----|____|----|____|----|____|----|____|----|____|----|____|----|____|____|____|____|
mosi  |____|----|----|____|____|----|----|____|____|____|____|----|----|----|----|____|____|____|____|____|____|
```

Mode 1 and the same byte. Data changes on rising edges and is sampled on falling ones.

```text
cycle | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  | 8  | 9  | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 | 18 | 19 | 20 |
cs_n  |----|____|____|____|____|____|____|____|____|____|____|____|____|____|____|____|____|____|----|----|----|
sck   |____|____|----|____|----|____|----|____|----|____|----|____|----|____|----|____|----|____|____|____|____|
mosi  |____|____|----|----|____|____|----|----|____|____|____|____|----|----|----|----|____|____|____|____|____|
```

## Proven

- In every mode, a slave that samples on the correct edge receives exactly the word that was accepted.
- Every word takes exactly 16 SCK edges.
- MOSI never changes on the edge that samples it.
- SCK rests at `cpol` while `cs_n` is high.

Where:

- `formal/spi_master.sby`: no failure within 60 clocks of reset, with `CLKS_PER_HALF=1`

## Simulated

- `bursts`: Random bursts, full duplex, against the pin-level slave.

## Limits

- The proof is bounded. It covers any sequence of words and modes that fits in that many clocks.
- One chip select, 8-bit words.
- The slave has half an SCK period, minus the round trip through the pins, to answer.

## Run it

```bash
make sim-spi_master
make formal-spi_master
```
