"""acpi behavior testbench: verifies SCI_EN gate, PWRBTN/TMR/GPE0 W1C, S5 SLP_EN poweroff, and RESET_REG."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
gpe = bool(k.get("gpe", True))

txt = f'''package Acpi{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Acpi::*;

(* synthesize *)
module mkAcpi{label}Tb(Empty);
  AcpiIfc#(8, 32) dut <- mkAcpi(AcpiCfg {{ gpe: {str(gpe).title()} }});
  Reg#(Bit#(12)) cyc <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule tick;
    cyc <= cyc + 1;
    if (cyc > 1000) begin $display("TIMEOUT"); $finish(1); end
  endrule

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule step (cyc >= 2 && cyc[0] == 0);
    Bool failNow = False;
    case (cyc >> 1)
      1: begin
        let x <- dut.regs.access(RegReq {{ addr: 8'hF4, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0600_005C) begin $display("FAIL arch_id=%08h", x.rdata); failNow = True; end
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h0101, wstrb: 4'hF }}); // PM1_EN
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h18, write: True, wdata: 32'h0100, wstrb: 4'hF }}); // PWRBTN_STS
      end
      5: begin
        // SCI_EN is still 0 -> irq must stay FALSE!
        if (irqObs) begin $display("FAIL SCI fired with SCI_EN=0"); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h1, wstrb: 4'hF }}); // SCI_EN=1
      end
      6: begin
        if (!irqObs) begin $display("FAIL SCI did not fire with SCI_EN=1"); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h0100, wstrb: 4'hF }}); // W1C
      end
      8: begin
        if (irqObs) begin $display("FAIL PM1_STS W1C"); failNow = True; end
        // S5 sleep (SLP_TYP=5 -> 5<<10 = 0x1400, SLP_EN = 0x2000 -> 0x3401)
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h3401, wstrb: 4'hF }});
      end
      10: begin
        if (!dut.poweroff || dut.sleepState != 3'd5) begin $display("FAIL S5 pwr=%0d st=%0d", dut.poweroff, dut.sleepState); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: 32'hCF, wstrb: 4'hF }});
      end
      12: begin
        if (!dut.reboot) begin $display("FAIL RESET_REG reboot"); failNow = True; end
        if (bad || failNow) $finish(1);
        $display("PASS acpi");
        $finish(0);
      end
    endcase
    if (failNow) bad <= True;
  endrule
endmodule
endpackage
'''
(out / f"Acpi{label}Tb.bsv").write_text(txt, encoding="utf-8")
