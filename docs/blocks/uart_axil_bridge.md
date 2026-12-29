# bedrock_uart_axil_bridge

Turns bytes from a UART into AXI4-Lite reads and writes.

```
  write:  'W' addr d0 d1 d2 d3   ->  status
  read:   'R' addr               ->  status d0 d1 d2 d3
```

Data is least significant byte first. status is the AXI response: 0 is OKAY,
2 is SLVERR (no such register, or read-only). One command at a time: the host
waits for the reply, and bytes that arrive before it is sent are dropped.

If the rest of a command doesn't arrive within TIMEOUT_CLKS, or a byte comes
in damaged, the command is abandoned. Without that, one lost byte would leave
the two ends out of step forever.

## Ports and parameters

```systemverilog
module bedrock_uart_axil_bridge #(
    parameter int unsigned TIMEOUT_CLKS = 2_700_000     // 100 ms at 27 MHz
) (
    input  logic        clk,
    input  logic        rst_n,                          // synchronous, active-low

    input  logic        rx_valid,                       // from bedrock_uart_rx
    input  logic [7:0]  rx_data,
    input  logic        rx_frame_err,
    output logic        tx_valid,                       // to bedrock_uart_tx
    input  logic        tx_ready,
    output logic [7:0]  tx_data,

    output logic        m_axil_awvalid,
    input  logic        m_axil_awready,
    output logic [7:0]  m_axil_awaddr,
    output logic [2:0]  m_axil_awprot,
    output logic        m_axil_wvalid,
    input  logic        m_axil_wready,
    output logic [31:0] m_axil_wdata,
    output logic [3:0]  m_axil_wstrb,
    input  logic        m_axil_bvalid,
    output logic        m_axil_bready,
    input  logic [1:0]  m_axil_bresp,
    output logic        m_axil_arvalid,
    input  logic        m_axil_arready,
    output logic [7:0]  m_axil_araddr,
    output logic [2:0]  m_axil_arprot,
    input  logic        m_axil_rvalid,
    output logic        m_axil_rready,
    input  logic [31:0] m_axil_rdata,
    input  logic [1:0]  m_axil_rresp
);
```

## Proven

- What goes on the bus is exactly what the host sent.
- Requests hold still until they are accepted.
- It never stays inside a half-received command for longer than the timeout.

Where:

- `formal/uart_axil_bridge.sby`: unbounded, by k-induction, with `TIMEOUT_CLKS=6`

## Simulated

- `registers_from_python`: Write and read back through every layer, from UART pin to register.
- `errors_are_reported`: A refused access raises BusError and leaves the link in step.
- `recovers_from_lost_bytes`: Cut a command short at every point; after the timeout all is well again.
- `button_and_bad_byte`: A press shows in STATUS and IRQ.done; a framing error in IRQ.error.

## Limits

- One command at a time.
- No checksum. A corrupted byte with a valid stop bit is taken at face value.

## Run it

```bash
make sim-regs_top
make formal-uart_axil_bridge
```
