# bedrock_bin2gray

Binary to Gray code. Consecutive values differ in exactly one bit.

## Ports and parameters

```systemverilog
module bedrock_bin2gray #(
    parameter int unsigned WIDTH = 5
) (
    input  logic [WIDTH-1:0] bin,
    output logic [WIDTH-1:0] gray
);
```

## Proven

- `bedrock_gray2bin` undoes it, for every value.
- Consecutive values differ in exactly one bit, including at the wrap from the last value to zero.

Where:

- `formal/gray.sby`: unbounded, by k-induction

## Limits

- Purely combinational. Register the result before it crosses clock domains.

## Run it

```bash
make formal-gray
```
