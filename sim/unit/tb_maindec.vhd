-- ============================================================================
-- VHDL Concepts Demonstrated in this file:
--
--   EXHAUSTIVE TEST  The main decoder has only 17 relevant input bits (opcode,
--       funct3, funct7), so the testbench tries all 131072 combinations instead
--       of selected examples.
--
--   INDEPENDENT MODEL  The expected behaviour is written in another form than
--       in the decoder (a list of RV32I encodings with don't-care bits, matched
--       with std_match), so that the same mistake is unlikely in both.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library std;
use std.env.all;
use work.core_pkg.all;

entity tb_maindec is
end entity tb_maindec;

architecture sim of tb_maindec is
  signal op           : std_logic_vector(6 downto 0) := (others => '0');
  signal funct3       : std_logic_vector(2 downto 0) := (others => '0');
  signal funct7       : std_logic_vector(6 downto 0) := (others => '0');
  signal result_src   : ResultSrc_t;
  signal mem_write    : std_logic;
  signal mem_read     : std_logic;
  signal branch       : std_logic;
  signal alu_src      : std_logic;
  signal reg_write    : std_logic;
  signal jump         : std_logic;
  signal jalr         : std_logic;
  signal imm_src      : ImmSrc_t;
  signal alu_op       : std_logic_vector(1 downto 0);
  signal mem_size     : std_logic_vector(1 downto 0);
  signal mem_unsigned : std_logic;
  signal branch_op    : BranchOp_t;
  signal src_a_sel    : SrcASel_t;

  -- Instruction effects: register write, memory write, memory read, jump,
  -- conditional branch.
  subtype effects_t is std_logic_vector(4 downto 0);
  constant NOTHING : effects_t := "00000";

  -- Encoding = funct7 & funct3 & opcode; '-' matches any bit.
  function model(e : std_logic_vector(16 downto 0)) return effects_t is
    variable u : std_ulogic_vector(16 downto 0);
  begin
    u := std_ulogic_vector(e);
    -- LUI, AUIPC
    if std_match(u, "----------0-10111") then return "10000"; end if;
    -- JAL, JALR
    if std_match(u, "----------1101111") then return "10010"; end if;
    if std_match(u, "-------0001100111") then return "10010"; end if;
    -- BEQ BNE / BLT BGE / BLTU BGEU
    if std_match(u, "-------00-1100011") then return "00001"; end if;
    if std_match(u, "-------1--1100011") then return "00001"; end if;
    -- LB LH / LW / LBU LHU
    if std_match(u, "-------00-0000011") then return "10100"; end if;
    if std_match(u, "-------0100000011") then return "10100"; end if;
    if std_match(u, "-------10-0000011") then return "10100"; end if;
    -- SB SH / SW
    if std_match(u, "-------00-0100011") then return "01000"; end if;
    if std_match(u, "-------0100100011") then return "01000"; end if;
    -- ADDI / SLTI SLTIU / XORI / ORI ANDI
    if std_match(u, "-------0000010011") then return "10000"; end if;
    if std_match(u, "-------01-0010011") then return "10000"; end if;
    if std_match(u, "-------1000010011") then return "10000"; end if;
    if std_match(u, "-------11-0010011") then return "10000"; end if;
    -- SLLI / SRLI SRAI
    if std_match(u, "00000000010010011") then return "10000"; end if;
    if std_match(u, "0-000001010010011") then return "10000"; end if;
    -- ADD SLL SLT SLTU XOR SRL OR AND / SUB / SRA
    if std_match(u, "0000000---0110011") then return "10000"; end if;
    if std_match(u, "01000000000110011") then return "10000"; end if;
    if std_match(u, "01000001010110011") then return "10000"; end if;
    return NOTHING;
  end function;
begin
  dut : entity work.maindec
    port map (
      op => op, funct3 => funct3, funct7 => funct7, result_src => result_src,
      mem_write => mem_write, mem_read => mem_read, branch => branch,
      alu_src => alu_src, reg_write => reg_write, jump => jump, jalr => jalr,
      imm_src => imm_src, alu_op => alu_op, mem_size => mem_size,
      mem_unsigned => mem_unsigned, branch_op => branch_op,
      src_a_sel => src_a_sel
    );

  stim : process
    variable e       : std_logic_vector(16 downto 0);
    variable actual  : effects_t;
    variable cond_br : std_logic;
    variable legal   : natural := 0;
  begin
    for i in 0 to 2**17 - 1 loop
      e := std_logic_vector(to_unsigned(i, 17));
      funct7 <= e(16 downto 10);
      funct3 <= e(9 downto 7);
      op     <= e(6 downto 0);
      wait for 1 ns;
      cond_br := '0';
      if branch = '1' and branch_op /= BR_NONE then
        cond_br := '1';
      end if;
      actual := reg_write & mem_write & mem_read & jump & cond_br;
      assert actual = model(e)
        report "maindec mismatch: funct7=" & to_string(e(16 downto 10))
               & " funct3=" & to_string(e(9 downto 7))
               & " opcode=" & to_string(e(6 downto 0))
               & " expected " & to_string(model(e)) & " got " & to_string(actual)
        severity error;
      if model(e) /= NOTHING then
        legal := legal + 1;
      end if;
    end loop;
    -- 5 groups accept every funct7 value (128 encodings per funct3), and the
    -- shifts and OP instructions exactly one. LUI/AUIPC/JAL accept any funct3.
    assert legal = 128 * (3 * 8 + 1 + 6 + 5 + 3 + 6) + 3 + 10
      report "unexpected number of legal encodings: " & integer'image(legal)
      severity error;
    report "tb_maindec: PASS" severity note;
    finish;
  end process;
end architecture sim;
