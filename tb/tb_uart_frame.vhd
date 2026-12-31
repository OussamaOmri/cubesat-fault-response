library ieee;
use std.env.finish;
use ieee.std_logic_1164.all;
use work.astra_pkg.all;

-- UART receiver + frame parser: a good frame, a wrong CRC, a frame cut off half-way.
entity tb_uart_frame is end;

architecture sim of tb_uart_frame is
  constant CPB : positive := 16;
  signal clk : std_logic := '0';
  signal rx : std_logic := '1';
  signal data : std_logic_vector(7 downto 0);
  signal valid, ok : std_logic;
  signal payload : std_logic_vector(23 downto 0);
  signal n_ok : natural := 0;
begin
  clk <= not clk after 5 ns;

  u_rx : entity work.uart_rx generic map (CLKS_PER_BIT => CPB)
    port map (clk => clk, rst => '0', rx => rx, data => data, valid => valid, frame_err => open);
  u_par : entity work.frame_parser generic map (SOF => SOF_BRAIN, IDLE_CLKS => 400)
    port map (clk => clk, rst => '0', byte_in => data, byte_valid => valid, ok => ok, payload => payload);

  process (clk) begin
    if rising_edge(clk) and ok = '1' then n_ok <= n_ok + 1; end if;
  end process;

  stim : process
    variable crc : std_logic_vector(7 downto 0) := x"00";

    procedure send(b : std_logic_vector(7 downto 0)) is
    begin
      rx <= '0'; wait for CPB * 10 ns;
      for i in 0 to 7 loop rx <= b(i); wait for CPB * 10 ns; end loop;
      rx <= '1'; wait for CPB * 10 ns;
    end procedure;
  begin
    wait for 100 ns;
    crc := crc8_update(crc8_update(crc8_update(x"00", x"01"), x"0A"), x"C8");
    send(SOF_BRAIN); send(x"01"); send(x"0A"); send(x"C8"); send(crc); wait for 1 us;
    assert n_ok = 1 and payload = x"010AC8" report "good frame" severity failure;
    send(SOF_BRAIN); send(x"01"); send(x"0A"); send(x"C8"); send(not crc); wait for 1 us;
    assert n_ok = 1 report "wrong CRC must be rejected" severity failure;
    send(SOF_BRAIN); send(x"01"); wait for 10 us;          -- cut off, then a good frame
    send(SOF_BRAIN); send(x"01"); send(x"0A"); send(x"C8"); send(crc); wait for 1 us;
    assert n_ok = 2 report "frame after a cut-off one" severity failure;
    report "TB_PASS";
    finish;
  end process;
end;
