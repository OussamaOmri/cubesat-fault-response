library ieee;
use std.env.finish;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.astra_pkg.all;

-- Whole circuit at the real baud rate (921600 at 100 MHz), with short time-outs.
entity tb_astra_muscle is end;

architecture sim of tb_astra_muscle is
  constant CPB : positive := 109;
  signal clk : std_logic := '0';
  signal brain_rx, telem_rx : std_logic := '1';
  signal rail_mask : std_logic_vector(3 downto 0);
  signal state : state_t;
begin
  clk <= not clk after 5 ns;

  dut : entity work.astra_muscle
    generic map (TIMEOUT_CLKS => 200_000, HOLD_CLKS => 100_000, WINDOW_CLKS => 50_000,
                 N_CH => 1, G_MIN => (0 => 0), G_MAX => (0 => 1000), G_STEP => (0 => 100), G_RUN => (0 => 8))
    port map (clk => clk, rst => '0', brain_rx => brain_rx, telem_rx => telem_rx, rail_mask => rail_mask, state => state);

  stim : process
    procedure send(signal rx : out std_logic; sof : std_logic_vector(7 downto 0); d : std_logic_vector(23 downto 0);
                   bad : boolean := false) is
      variable f : std_logic_vector(39 downto 0);
      variable crc : std_logic_vector(7 downto 0) := x"00";
    begin
      for i in 2 downto 0 loop crc := crc8_update(crc, d(8 * i + 7 downto 8 * i)); end loop;
      if bad then crc := not crc; end if;
      f := sof & d & crc;
      for i in 4 downto 0 loop
        rx <= '0'; wait for CPB * 10 ns;
        for k in 0 to 7 loop rx <= f(8 * i + k); wait for CPB * 10 ns; end loop;
        rx <= '1'; wait for CPB * 10 ns;
      end loop;
      wait for 5 us;
    end procedure;
    procedure heartbeats(n : positive) is
    begin
      for i in 1 to n loop send(brain_rx, SOF_BRAIN, x"020000"); wait for 100 us; end loop;
    end procedure;
  begin
    wait for 1 us;
    heartbeats(1);
    assert state = NORMAL and rail_mask = "0111" report "start in NORMAL" severity failure;

    send(brain_rx, SOF_BRAIN, x"010AC8", bad => true);
    assert state = NORMAL report "a damaged frame must not act" severity failure;

    send(brain_rx, SOF_BRAIN, x"010AC8");                  -- model alert: severity 10, risk 200
    assert state = BACKUP and rail_mask = "1011" report "model alert -> BACKUP" severity failure;
    heartbeats(40);
    assert state = NORMAL report "back to NORMAL" severity failure;

    send(telem_rx, SOF_TELEM, x"0007D0");                  -- channel 0, value 2000: above the limit
    assert state = ISOLATE and rail_mask = "0011" report "guard alone -> ISOLATE" severity failure;
    heartbeats(40);

    wait for 3 ms;                                         -- brain silent
    assert state = SAFE and rail_mask = "0010" report "silent brain -> SAFE" severity failure;
    heartbeats(3);
    assert state /= SAFE report "three heartbeats leave SAFE" severity failure;
    report "TB_PASS";
    finish;
  end process;
end;
