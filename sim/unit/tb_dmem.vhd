-- ============================================================================
-- VHDL Concepts Demonstrated in this file:
--
--   CLOCKED MEMORY TESTBENCH  Drives the memory port on one clock edge and
--       checks the registered read data after the next one. Procedures with
--       signal parameters keep each check on one line.
--
--   PROCESS-LOCAL PROCEDURES  Procedures declared inside a process can drive
--       the signals of the architecture directly, without passing them.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
library std;
use std.env.all;
use work.core_pkg.all;

entity tb_dmem is
end entity tb_dmem;

architecture sim of tb_dmem is
  constant CLK_PERIOD : time := 10 ns;
  signal clk   : std_logic := '0';
  signal addr  : word_t := (others => '0');
  signal wdata : word_t := (others => '0');
  signal rdata : word_t;
  signal wstrb : std_logic_vector(3 downto 0) := "0000";
  signal write : std_logic := '0';
  signal read  : std_logic := '0';
begin
  -- 64 words = 256 bytes, at 0x2000_0000.
  dut : entity work.dmem
    generic map (WORDS => 64, BASE_ADDR => x"20000000")
    port map (clk => clk, addr => addr, wdata => wdata, rdata => rdata,
              wstrb => wstrb, write => write, read => read);

  clk <= not clk after CLK_PERIOD / 2;

  stim : process
    procedure store(a : word_t; d : word_t; s : std_logic_vector(3 downto 0)) is
    begin
      addr  <= a;
      wdata <= d;
      wstrb <= s;
      write <= '1';
      wait until rising_edge(clk);
      write <= '0';
      wait for 1 ns;
    end procedure;

    procedure check(a : word_t; expected : word_t; label_in : string) is
    begin
      addr <= a;
      read <= '1';
      wait until rising_edge(clk);
      read <= '0';
      wait for 1 ns;
      assert rdata = expected
        report "dmem mismatch (" & label_in & "): expected " & to_hstring(expected)
               & " got " & to_hstring(rdata)
        severity error;
    end procedure;
  begin
    -- Word store and load, first and last word.
    store(x"20000000", x"11223344", "1111");
    store(x"200000FC", x"55667788", "1111");
    check(x"20000000", x"11223344", "first word");
    check(x"200000FC", x"55667788", "last word");

    -- Byte lanes.
    store(x"20000000", x"AABBCCDD", "0001");
    check(x"20000000", x"112233DD", "lane 0");
    store(x"20000000", x"AABBCCDD", "0010");
    check(x"20000000", x"1122CCDD", "lane 1");
    store(x"20000000", x"AABBCCDD", "0100");
    check(x"20000000", x"11BBCCDD", "lane 2");
    store(x"20000000", x"AABBCCDD", "1000");
    check(x"20000000", x"AABBCCDD", "lane 3");

    -- Read output holds its value while read = '0'.
    addr <= x"200000FC";
    wait until rising_edge(clk);
    wait for 1 ns;
    assert rdata = x"AABBCCDD" report "rdata changed while read = '0'" severity error;

    -- Stores outside the memory must not change it.
    store(x"00000000", x"DEADDEAD", "1111");
    check(x"20000000", x"AABBCCDD", "store to the code region");
    store(x"20000100", x"DEADDEAD", "1111");
    check(x"20000000", x"AABBCCDD", "store just above the memory");
    store(x"1FFFFFFC", x"DEADDEAD", "1111");
    check(x"200000FC", x"55667788", "store just below the memory");
    store(x"A0000000", x"DEADDEAD", "1111");
    check(x"20000000", x"AABBCCDD", "store with address bit 31 set");

    report "tb_dmem: PASS" severity note;
    finish;
  end process;
end architecture sim;
