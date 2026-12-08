package Acpi;

import ConfigReg::*;
import RegIf::*;
import AcpiRegs::*;

typedef struct {
  Bool gpe;
} AcpiCfg;

interface AcpiIfc#(numeric type aw, numeric type dw);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
  (* always_ready *) method Bool poweroff;
  (* always_ready *) method Bool reboot;
  (* always_ready *) method Bit#(3) sleepState;
endinterface

module mkAcpi#(AcpiCfg cfg)(AcpiIfc#(aw, dw))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw),
              Add#(_w0, 1, dw), Add#(_w1, 3, dw), Add#(_w2, 8, dw),
              Add#(_w3, 16, dw), Add#(_w4, 32, dw));

  AcpiRegsIfc#(aw, dw) r <- mkAcpiRegs(AcpiRegsCfg { gpe: cfg.gpe });

  Reg#(Bit#(24)) pmTmrR  <- mkConfigReg(0);
  Reg#(Bool)     pwrOffR <- mkConfigReg(False);
  Reg#(Bool)     rebootR <- mkConfigReg(False);
  Reg#(Bit#(3))  slpStR  <- mkConfigReg(0);

  Reg#(Bit#(16)) pmInj[2]  <- mkCReg(2, 0);
  Reg#(Bit#(16)) gpeInj[2] <- mkCReg(2, 0);
  Reg#(Bool)     slpPend[2] <- mkCReg(2, False);
  Reg#(Bool)     rstPend[2] <- mkCReg(2, False);
  Reg#(Bit#(8))  rstVal[2]  <- mkCReg(2, 0);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    r.arch_id_in(32'h0600_005C);
    r.cap_in({ 31'b0, pack(cfg.gpe) });
    r.version_in(32'h0001_0000);
    r.pm_tmr_in(zeroExtend(pmTmrR));
  endrule

  rule step_acpi;
    Bit#(24) step = truncate((r.pm_step == 0) ? 32'd1 : r.pm_step);
    Bit#(25) nx25 = zeroExtend(pmTmrR) + zeroExtend(step);
    pmTmrR <= truncate(nx25);

    Bit#(16) pmSet = pmInj[0];
    if (pmInj[0] != 0) pmInj[0] <= 0;
    if (nx25[23] != pmTmrR[23]) pmSet = pmSet | 16'h0001; // TMR_STS on bit23 toggle
    if (pmSet != 0) r.pm1_sts_set(pmSet);

    if (cfg.gpe && gpeInj[0] != 0) begin
      r.gpe0_sts_set(gpeInj[0]);
      gpeInj[0] <= 0;
    end

    if (slpPend[0]) begin
      slpPend[0] <= False;
      if (r.pm1_cnt_slp_en == 1'b1) begin
        slpStR  <= r.pm1_cnt_slp_typ;
        pwrOffR <= (r.pm1_cnt_slp_typ == 3'd5);
      end
    end
    if (rstPend[0]) begin
      rstPend[0] <= False;
      if (rstVal[0] == 8'hCF) rebootR <= True;
    end
  endrule

  rule catch_sw;
    if (r.pwrbtn_inj_wr) pmInj[1] <= pmInj[1] | r.pwrbtn_inj_wr_val;
    if (cfg.gpe && r.gpe0_inj_wr) gpeInj[1] <= gpeInj[1] | r.gpe0_inj_wr_val;
    if (r.pm1_cnt_slp_en_wr) slpPend[1] <= True;
    if (r.reset_reg_wr) begin rstPend[1] <= True; rstVal[1] <= r.reset_reg_wr_val; end
  endrule

  Bool sciPm  = ((r.pm1_sts & r.pm1_en) != 0);
  Bool sciGpe = cfg.gpe && ((r.gpe0_sts & r.gpe0_en) != 0);

  interface regs = r.regs;
  method Bool irq = (r.pm1_cnt_sci_en == 1'b1) && (sciPm || sciGpe);
  method Bool poweroff = pwrOffR;
  method Bool reboot = rebootR;
  method Bit#(3) sleepState = slpStR;
endmodule

endpackage
