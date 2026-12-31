library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.astra_pkg.all;
use work.astra_limits_pkg.all;

-- FPGA top level ("muscle"). brain_rx: frames from the brain board. telem_rx: sensor frames.
-- rail_mask: bit0 payload, bit1 comms, bit2 aux, bit3 backup.
entity astra_muscle is
  generic (
    CLKS_PER_BIT : positive := 109;           -- 921600 baud at 100 MHz
    TIMEOUT_CLKS : positive := 50_000_000;    -- brain silent after 500 ms
    HOLD_CLKS    : positive := 5_000_000;     -- 50 ms per step down
    WINDOW_CLKS  : positive := 500_000_000;   -- 5 s
    N_CH         : positive := LIMIT_MIN'length;
    G_MIN        : int_arr  := LIMIT_MIN;
    G_MAX        : int_arr  := LIMIT_MAX;
    G_STEP       : int_arr  := MAX_STEP;
    G_RUN        : int_arr  := MAX_RUN
  );
  port (
    clk, rst  : in  std_logic;
    brain_rx  : in  std_logic;
    telem_rx  : in  std_logic;
    rail_mask : out std_logic_vector(3 downto 0);
    state     : out state_t
  );
end;

architecture rtl of astra_muscle is
  signal b_data, t_data : std_logic_vector(7 downto 0);
  signal b_valid, t_valid, b_ok, t_ok : std_logic;
  signal b_pl, t_pl : std_logic_vector(23 downto 0);
  signal alive, assess_valid, silent, g_trip, tgt_valid : std_logic;
  signal g_sev, tgt_sev : std_logic_vector(3 downto 0);
begin
  b_rx : entity work.uart_rx generic map (CLKS_PER_BIT => CLKS_PER_BIT)
    port map (clk => clk, rst => rst, rx => brain_rx, data => b_data, valid => b_valid, frame_err => open);
  b_par : entity work.frame_parser generic map (SOF => SOF_BRAIN, IDLE_CLKS => 37 * CLKS_PER_BIT)
    port map (clk => clk, rst => rst, byte_in => b_data, byte_valid => b_valid, ok => b_ok, payload => b_pl);

  -- payload = type, severity, risk. Both frame types show that the brain is alive.
  assess_valid <= '1' when b_ok = '1' and b_pl(23 downto 16) = x"01" else '0';
  alive        <= '1' when assess_valid = '1' or (b_ok = '1' and b_pl(23 downto 16) = x"02") else '0';

  t_rx : entity work.uart_rx generic map (CLKS_PER_BIT => CLKS_PER_BIT)
    port map (clk => clk, rst => rst, rx => telem_rx, data => t_data, valid => t_valid, frame_err => open);
  t_par : entity work.frame_parser generic map (SOF => SOF_TELEM, IDLE_CLKS => 37 * CLKS_PER_BIT)
    port map (clk => clk, rst => rst, byte_in => t_data, byte_valid => t_valid, ok => t_ok, payload => t_pl);
  guard : entity work.reflex_guard generic map (N_CH => N_CH, G_MIN => G_MIN, G_MAX => G_MAX, G_STEP => G_STEP, G_RUN => G_RUN)
    port map (clk => clk, rst => rst, tel_ok => t_ok, tel_ch => t_pl(23 downto 16), tel_val => signed(t_pl(15 downto 0)),
              trip => g_trip, sev => g_sev);

  arb : entity work.arbiter generic map (WINDOW_CLKS => WINDOW_CLKS)
    port map (clk => clk, rst => rst, guard_trip => g_trip, guard_sev => g_sev, assess_valid => assess_valid,
              assess_sev => b_pl(11 downto 8), assess_risk => b_pl(7 downto 0), target_valid => tgt_valid, target_sev => tgt_sev);
  wd : entity work.watchdog generic map (TIMEOUT_CLKS => TIMEOUT_CLKS)
    port map (clk => clk, rst => rst, alive => alive, silent => silent);
  fsm : entity work.action_fsm generic map (HOLD_CLKS => HOLD_CLKS)
    port map (clk => clk, rst => rst, target_valid => tgt_valid, target_sev => tgt_sev, silent => silent, alive => alive,
              state => state, rail_mask => rail_mask);
end;
