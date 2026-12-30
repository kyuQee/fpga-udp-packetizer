# FPGA UDP Packetizer

Lightweight, AXI4-Lite configurable UDP/IPv4 transmit and receive IP cores for Xilinx 7-Series FPGAs (Artix-7, Kintex-7, Spartan-7), built for the AMD/Xilinx AXI 1G/2.5G Ethernet Subsystem (Vivado 2025.2).

## IP Cores

| Core | VLNV | Top Module | Summary | Docs |
| :--- | :--- | :--- | :--- | :--- |
| **`fpga_udp_tx`** | `io.github.kyuqee:user:fpga_udp_tx:1.0` | `eth_packet` | Buffered TX engine (BRAM ring buffer). Wraps 32-bit words in Eth/IPv4/UDP + 16-bit seq num; drives `m_axis_txc` & `m_axis_txd`. Software-configurable DST IP/MAC, optional UDP checksum. | [HTML](fpga_udp_tx/doc/fpga_udp_tx.html) · [PDF](fpga_udp_tx/doc/fpga_udp_tx.pdf) |
| **`fpga_udp_rx`** | `io.github.kyuqee:user:fpga_udp_rx:1.0` | `eth_rx_packet` | Cut-through RX engine (1-cycle latency, 0 BRAMs). Connects to `s_axis_rxs` & `s_axis_rxd`, validates headers/IPv4 checksum, strips headers & Ethernet padding, tracks sequence gaps, streams 32-bit payload out. | [HTML](fpga_udp_rx/doc/fpga_udp_rx.html) |

## Quick Start (Vivado)

1. Clone this repository.
2. In Vivado: **Settings → IP → Repository → `+`**, and select the repo root directory.
3. Add **FPGA UDP Packetizer TX** and/or **FPGA UDP Depacketizer RX** to your Block Design and connect them to the AXI Ethernet Subsystem (`m_axis_txc`/`m_axis_txd` for TX, `s_axis_rxs`/`s_axis_rxd` for RX).
4. Configure and enable over AXI4-Lite:
   - **TX:** Write `DST_IP` (`0x04`), `DST_MAC_LO` (`0x08`), `DST_MAC_HI` (`0x0C`), then set `CTRL[0] = 1` (`0x00`).
   - **RX:** Optionally write `SRC_IP_FILTER` (`0x04`, `0` = accept any), then set `CTRL[0] = 1` (`0x00`).

## Wire Format

Both cores share a single-clock, 32-bit AXI-Stream layout with no ARP overhead:

- **Beats 0–10 (44 bytes):** Ethernet (14 B) + IPv4 (20 B) + UDP (8 B) + 16-bit big-endian sequence number (2 B).
- **Beats 11..10+N (4N bytes):** Raw 32-bit payload words (`[7:0]` transmitted first, no byte swapping).
- **MTU:** Supports `N = 1..367` words (48–1512 bytes without FCS; fits standard 1500-byte MTU).

## Repository Layout

```text
.
├── fpga_udp_tx/   # TX IP core (src, xgui, doc, component.xml)
└── fpga_udp_rx/   # RX IP core (src, xgui, doc, component.xml)
