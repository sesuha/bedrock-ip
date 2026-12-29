# bedrock_gray2bin

Gray code to binary: each bit is the XOR of all Gray bits at or above it.

## Ports and parameters

```systemverilog
module bedrock_gray2bin #(
    parameter int unsigned WIDTH = 5
) (
    input  logic [WIDTH-1:0] gray,
    output logic [WIDTH-1:0] bin
);
```

## Proven

- `bedrock_bin2gray` undoes it, for every value.

Where:

- `formal/gray.sby`: unbounded, by k-induction

## Limits

- Purely combinational, and the lowest bit depends on every bit above it.

## Run it

```bash
make formal-gray
```
