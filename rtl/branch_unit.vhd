-- ============================================================================
-- VHDL Concepts Demonstrated in this file:
--
--   RESOURCE SHARING  RV32I has six branch conditions, but they need only two
--       comparisons: "equal" and "less than". The other four are the inverted
--       results or use the other signedness. Computing each comparison once
--       and selecting afterwards gives less logic than one comparator per
--       condition. This matters here, because the branch decision is at the
--       end of the slowest path of the core.
--
--   SIGNED / UNSIGNED comparisons  The same 32-bit vector can represent either
--       a signed or an unsigned integer. Inverting the top bit of both operands
--       turns a signed comparison into an unsigned one: it moves the negative
--       numbers (top bit 1) below the positive ones.
--
--   SELECTED SIGNAL ASSIGNMENT  `with ... select` describes a multiplexer. All
--       values of the enumeration are listed, so no default is needed.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.core_pkg.all;

-- ============================================================================
-- Entity: branch_unit
-- Combinational comparator dedicated to branch decisions. Evaluates RS1/RS2
-- in parallel with ALU work so the branch outcome is available within the
-- execute stage.
-- Supported BranchOp_t modes (RV32I): BR_NONE, BR_EQ/NE, BR_LT/GE, BR_LTU/GEU.
-- ============================================================================

entity branch_unit is
  port (
    op       : in  BranchOp_t;
    rs1_data : in  word_t;
    rs2_data : in  word_t;
    taken    : out std_logic
  );
end entity branch_unit;

architecture rtl of branch_unit is
  signal flip_top : std_logic;   -- '1' for the signed conditions
  signal cmp_a    : unsigned(word_t'range) := (others => '0');
  signal cmp_b    : unsigned(word_t'range) := (others => '0');
  signal is_eq    : std_logic;
  signal is_lt    : std_logic;
begin
  -- BLT/BGE compare signed numbers, BLTU/BGEU unsigned ones.
  flip_top <= '1' when op = BR_LT or op = BR_GE else '0';
  cmp_a    <= unsigned(std_logic_vector'((rs1_data(31) xor flip_top) & rs1_data(30 downto 0)));
  cmp_b    <= unsigned(std_logic_vector'((rs2_data(31) xor flip_top) & rs2_data(30 downto 0)));

  -- The two comparisons.
  is_eq <= '1' when rs1_data = rs2_data else '0';
  is_lt <= '1' when
           -- synthesis translate_off
           -- Before reset the operands are undefined in simulation.
           addr_valid(std_logic_vector(cmp_a)) and addr_valid(std_logic_vector(cmp_b)) and
           -- synthesis translate_on
           cmp_a < cmp_b else '0';

  -- Purpose: Select the condition that the instruction asks for.
  with op select taken <=
    is_eq     when BR_EQ,
    not is_eq when BR_NE,
    is_lt     when BR_LT | BR_LTU,
    not is_lt when BR_GE | BR_GEU,
    '0'       when BR_NONE;
end architecture rtl;
