-- ============================================================================
-- VHDL Concepts Demonstrated in this file:
--
--   GENERATE STATEMENT  `if ... generate` creates or omits blocks of hardware
--       based on a compile-time boolean generic. The FORWARDING_ENABLE
--       generic lets the same code produce either a forwarding-capable or
--       a stall-only hazard unit -- without any run-time cost.
--
--   BOOLEAN EXPRESSIONS for control  VHDL booleans (true/false) differ from
--       std_logic ('0'/'1'). The hazard unit uses boolean conditions inside
--       if-generate but std_logic signals for outputs -- a common pattern
--       when mixing structural-level decisions with port-level data.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;

-- ============================================================================
-- Entity: hazard_unit
-- Classic 5-stage hazard unit with forwarding, load-use stall, and flush.
-- Mirrors the Harris & Harris pipeline control flow.
--
-- Purely combinational: it looks at the instructions that are in D, E, M and W in
-- this cycle and decides what the pipeline registers do at the next clock edge.
--
--   ForwardAE/BE  where the operands of the instruction in E come from
--   StallF        the PC keeps its value
--   StallD        the instruction in D stays there
--   FlushD        a bubble enters D, instead of the instruction in F
--   FlushE        a bubble enters E, instead of the instruction in D
--
-- The unit compares register *fields* (bits 19:15 and 24:20 of the instruction).
-- Instructions without rs1 or rs2 have immediate bits there, which can look like
-- a register number. This never gives a wrong result: a forwarded value that the
-- instruction does not use is ignored by the operand muxes, and a stall that was
-- not needed only costs a cycle.
-- ============================================================================

entity hazard_unit is
  generic (
    FORWARDING_ENABLE : boolean := true
  );
  port (
    Rs1D         : in  std_logic_vector(4 downto 0);
    Rs2D         : in  std_logic_vector(4 downto 0);
    Rs1E         : in  std_logic_vector(4 downto 0);
    Rs2E         : in  std_logic_vector(4 downto 0);
    RdE          : in  std_logic_vector(4 downto 0);
    RdM          : in  std_logic_vector(4 downto 0);
    RdW          : in  std_logic_vector(4 downto 0);
    PCSrcE       : in  std_logic;
    ResultSrcEb0 : in  std_logic;
    RegWriteE    : in  std_logic;
    RegWriteM    : in  std_logic;
    MemReadM     : in  std_logic;
    RegWriteW    : in  std_logic;
    ForwardAE    : out std_logic_vector(1 downto 0);
    ForwardBE    : out std_logic_vector(1 downto 0);
    StallF       : out std_logic;
    StallD       : out std_logic;
    FlushD       : out std_logic;
    FlushE       : out std_logic
  );
end entity hazard_unit;

architecture rtl of hazard_unit is
  function is_zero(reg : std_logic_vector(4 downto 0)) return boolean is
  begin
    return reg = "00000";
  end function;
  signal stallD_i : std_logic;
begin

  -- ==========================================================================
  -- FORWARDING ENABLED
  -- ==========================================================================
  -- With forwarding paths from M and W back to the E-stage ALU inputs, most RAW
  -- (Read-After-Write) data hazards are resolved without stalling. The remaining
  -- one is the load-use case. A load presents its address to the data memory in
  -- M, and the data comes out of the memory in W. The next instruction would be
  -- in E while the load is in M, one cycle too early, so it must wait one cycle.
  -- ==========================================================================
  gen_fwd : if FORWARDING_ENABLE generate
    signal lwStallD_b : boolean;
  begin

    -- ---- Data-forwarding mux control ------------------------------------
    -- ForwardAE / ForwardBE select which value feeds each ALU operand:
    --   "00" --> register-file output (no hazard, or source is x0)
    --   "10" --> ALUResultM           (forward from M stage)
    --   "01" --> ResultW              (forward from W stage)
    --
    -- Priority rule: M before W. When two in-flight instructions write
    -- the same register, the one in M is *newer* (entered the pipe later),
    -- so its result must take precedence.
    --
    -- Example of why priority matters:
    --   add x1, x2, x3   (now in W, has an old x1)
    --   sub x1, x4, x5   (now in M, has the newest x1)
    --   or  x6, x1, x7   (now in E, needs the newest x1 --> forward from M)
    -- Purpose: Forwarding mux selects (combinational). Generates ForwardAE/BE
    -- with M-stage priority over W-stage, and blocks unsafe forwarding from
    -- loads (MemReadM=1).
    p_forward_select : process(Rs1E, Rs2E, RdM, RdW, RegWriteM, RegWriteW, MemReadM)
    begin
      ForwardAE <= "00";
      ForwardBE <= "00";

      -- ----- ForwardAE (first ALU source, Rs1) ---------------------------
      if not is_zero(Rs1E) then
        -- x0 is hardwired to zero -- never a hazard source, skip it.

        -- M-stage forwarding: the producer is one instruction ahead, and its
        -- result is ALUResultM. Two kinds of instructions in M write a register
        -- with something else than ALUResultM:
        --   * A load: ALUResultM is the memory address, not the data. The
        --     MemReadM guard excludes it. The load-use stall below already
        --     keeps a dependent instruction out of E in this cycle, so the
        --     guard never decides; it makes the condition safe on its own.
        --   * JAL/JALR: ALUResultM is the jump target, not the link address
        --     PC+4. No guard is needed: the two instructions behind a jump are
        --     flushed, so E holds a bubble while the jump is in M and in W.
        if (Rs1E = RdM) and RegWriteM = '1' and MemReadM = '0' then
          ForwardAE <= "10";

        -- W-stage forwarding: the producer is two instructions ahead, or it is
        -- a load one instruction ahead after its stall. ResultW is the value
        -- that is written to the register file, so it is right for every kind
        -- of instruction.
        elsif (Rs1E = RdW) and RegWriteW = '1' then
          ForwardAE <= "01";
        end if;
      end if;

      -- ----- ForwardBE (second ALU source, Rs2) -- same rules -------------
      if not is_zero(Rs2E) then
        if (Rs2E = RdM) and RegWriteM = '1' and MemReadM = '0' then
          ForwardBE <= "10";
        elsif (Rs2E = RdW) and RegWriteW = '1' then
          ForwardBE <= "01";
        end if;
      end if;
    end process p_forward_select;

    -- ---- Load-use stall -------------------------------------------------
    -- Issue: a load is in E (ResultSrcEb0='1'), and the next instruction, in D,
    -- reads the register that it loads. Without a stall:
    --
    --   cycle          n        n+1      n+2
    --   load           E        M        W   <- data available here
    --   next           D        E   <- needed here, one cycle too early
    --
    -- Solution: keep the instruction in D (and the PC) for one cycle and send a
    -- bubble to E. One cycle later the load is in W, and ResultW is forwarded:
    --
    --   cycle          n        n+1      n+2
    --   load           E        M        W
    --   next           D        D        E   <- ForwardAE/BE = "01"
    --   (bubble)                E        M
    --
    -- The is_zero guards avoid stalls for x0, which is always zero.
    lwStallD_b <= (ResultSrcEb0 = '1') and
                  ((Rs1D = RdE and not is_zero(Rs1D)) or
                   (Rs2D = RdE and not is_zero(Rs2D)));

    stallD_i <= '1' when lwStallD_b else '0';
  end generate gen_fwd;

  -- ==========================================================================
  -- FORWARDING DISABLED
  -- ==========================================================================
  -- Without bypass paths the ALU always reads from the register file. Every RAW
  -- hazard must therefore be resolved by stalling: the instruction waits in D
  -- until the producing instruction has left W. This is simpler, but slow: an
  -- instruction that uses the result of the one before it waits three cycles.
  -- ==========================================================================
  gen_no_fwd : if not FORWARDING_ENABLE generate
    signal lwStallD_b  : boolean;
    signal rawStallD_b : boolean;
  begin
    -- No forwarding paths -- muxes permanently select the register-file
    -- output ("00").
    ForwardAE <= "00";
    ForwardBE <= "00";

    -- ---- Load-use stall -------------------------------------------------
    -- Same check as in the forwarding-enabled case. In this mode it is a subset
    -- of the RAW stall below (a load in E also has RegWriteE='1'), so it changes
    -- nothing; it is kept to mirror the textbook decomposition.
    lwStallD_b <= (ResultSrcEb0 = '1') and
                  ((Rs1D = RdE and not is_zero(Rs1D)) or
                   (Rs2D = RdE and not is_zero(Rs2D)));

    -- ---- General RAW stall ----------------------------------------------
    -- Issue: the instruction in D reads a register (Rs1D or Rs2D) that an
    -- instruction in E, M, or W is going to write.
    --
    -- Solution: keep it in D, and send bubbles to E, until none of the three
    -- matches any more.
    --
    -- The W term is not strictly necessary: the register file has a bypass, so
    -- an instruction in D already reads the value that W writes in this cycle.
    -- It is kept so that this mode does not depend on the bypass; it costs one
    -- cycle per hazard.
    --
    -- Guards that prevent stalls for instructions that write no register:
    --
    --   * RegWriteE/M/W = '1': stores and branches have no rd. They have
    --     immediate bits in that field, which can look like a register number.
    --
    --   * not is_zero(RdE/M/W): a write to x0 is ignored, for example by
    --     "jal x0, ..." (the j pseudo-instruction) and by nop.
    rawStallD_b <=
      ((Rs1D = RdE or Rs2D = RdE) and RegWriteE = '1' and not is_zero(RdE)) or
      ((Rs1D = RdM or Rs2D = RdM) and RegWriteM = '1' and not is_zero(RdM)) or
      ((Rs1D = RdW or Rs2D = RdW) and RegWriteW = '1' and not is_zero(RdW));

    stallD_i <= '1' when (lwStallD_b or rawStallD_b) else '0';
  end generate gen_no_fwd;

  -- ==========================================================================
  -- Common stall / flush outputs (identical for both modes)
  -- ==========================================================================

  -- StallF / StallD: keep the PC, and the instruction in D, until the data hazard
  -- is over. The instruction word itself is not in a flip-flop of the datapath
  -- but in the output register of the IMEM; imem_en (fetch_stage) holds it.
  --
  -- Interaction with taken branches:
  -- Issue: in stall-only mode a JAL/JALR in E can cause both a data stall (it
  -- writes a register that the wrong-path instruction in D reads) and a
  -- redirect (PCSrcE='1') in the same cycle. The redirect must win.
  -- Solution: the "and not PCSrcE" term releases both stalls.
  --   * StallF: without it the PC would keep its value and the jump would be
  --     lost.
  --   * StallD: without it the wrong-path instruction would stay in D. FlushD
  --     clears the PC registers of D, but not the instruction itself: that is
  --     held by the IMEM output register, which is only replaced or masked
  --     (imem_en, flush_d_hold) when StallD='0'.
  StallF <= stallD_i and not PCSrcE;
  StallD <= stallD_i and not PCSrcE;

  -- When a branch/jump resolves as taken in E, the two younger instructions were
  -- fetched from the fall-through path and must not execute. One is in D and the
  -- other in F. At the next clock edge they would enter E and D, so the
  -- registers of those two stages are cleared instead.

  -- FlushD: kills the wrong-path instruction that is in F now. D receives a
  -- bubble instead of it.
  FlushD <= PCSrcE;

  -- FlushE: E receives a bubble instead of the instruction that is in D, in two
  -- independent situations:
  --   1. Data stall -- the instruction in D must wait. Without the bubble it
  --      would enter E now, with an operand that is not ready, and once more
  --      when the stall ends. The instruction that is in E now is not affected:
  --      it moves on to M.
  --   2. Taken branch -- the instruction in D is on the wrong path.
  FlushE <= stallD_i or PCSrcE;

end architecture rtl;
