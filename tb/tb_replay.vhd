library ieee;
use std.env.finish;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_textio.all;
use std.textio.all;
use work.astra_pkg.all;

-- Real data through the whole circuit. For every segment: its telemetry samples (sim/telem_replay.txt), then the brain's frame
-- (sim/replay_frames.hex). Writes the highest state level after each part to sim/replay_result.csv. Bit time shortened to 8 clocks.
entity tb_replay is end;

architecture sim of tb_replay is
  constant CPB : positive := 8;
  signal clk : std_logic := '0';
  signal rst : std_logic := '0';
  signal brain_rx, telem_rx : std_logic := '1';
  signal state : state_t;
  signal max_lvl : natural := 0;
begin
  clk <= not clk after 5 ns;

  dut : entity work.astra_muscle
    generic map (CLKS_PER_BIT => CPB, TIMEOUT_CLKS => 2_000_000, HOLD_CLKS => 5000)
    port map (clk => clk, rst => rst, brain_rx => brain_rx, telem_rx => telem_rx, rail_mask => open, state => state);

  process (clk) begin
    if rising_edge(clk) then
      if rst = '1' then max_lvl <= 0; elsif state_t'pos(state) > max_lvl then max_lvl <= state_t'pos(state); end if;
    end if;
  end process;

  stim : process
    file ft : text open read_mode is "sim/telem_replay.txt";
    file fb : text open read_mode is "sim/replay_frames.hex";
    file fo : text open write_mode is "sim/replay_result.csv";
    variable l, o : line;
    variable ch, n, v, lvl_guard : integer;
    variable slot : natural := 0;
    variable f : std_logic_vector(39 downto 0);
    variable d : std_logic_vector(23 downto 0);
    variable crc : std_logic_vector(7 downto 0);

    procedure send(signal rx : out std_logic; x : std_logic_vector(39 downto 0)) is
    begin
      for i in 4 downto 0 loop
        rx <= '0'; wait for CPB * 10 ns;
        for k in 0 to 7 loop rx <= x(8 * i + k); wait for CPB * 10 ns; end loop;
        rx <= '1'; wait for CPB * 10 ns;
      end loop;
    end procedure;
  begin
    write(o, string'("slot,lvl_guard,lvl_all")); writeline(fo, o);
    while not endfile(ft) loop
      rst <= '1'; wait for 50 ns; rst <= '0'; wait for 50 ns;
      readline(ft, l); read(l, ch); read(l, n);
      for i in 1 to n loop
        readline(ft, l); read(l, v);
        d := std_logic_vector(to_unsigned(ch, 8)) & std_logic_vector(to_signed(v, 16));
        crc := x"00";
        for b in 2 downto 0 loop crc := crc8_update(crc, d(8 * b + 7 downto 8 * b)); end loop;
        send(telem_rx, SOF_TELEM & d & crc);
      end loop;
      wait for 200 ns;
      lvl_guard := max_lvl;
      readline(fb, l); hread(l, f);
      send(brain_rx, f);
      wait for 200 ns;
      write(o, slot); write(o, string'(",")); write(o, lvl_guard); write(o, string'(",")); write(o, max_lvl); writeline(fo, o);
      slot := slot + 1;
    end loop;
    report "TB_PASS";
    finish;
  end process;
end;
