library ieee;
use std.env.finish;
use ieee.std_logic_1164.all;
use work.astra_pkg.all;

-- Up at once, down one step at a time, SAFE on silence, SAFE left after 3 good frames.
entity tb_action_fsm is end;

architecture sim of tb_action_fsm is
  signal clk : std_logic := '0';
  signal target_valid, silent, alive : std_logic := '0';
  signal target_sev : std_logic_vector(3 downto 0) := x"0";
  signal state : state_t;
  signal rail_mask : std_logic_vector(3 downto 0);
begin
  clk <= not clk after 5 ns;

  dut : entity work.action_fsm generic map (HOLD_CLKS => 10)
    port map (clk => clk, rst => '0', target_valid => target_valid, target_sev => target_sev, silent => silent,
              alive => alive, state => state, rail_mask => rail_mask);

  stim : process
    procedure tick(n : positive := 1) is begin for i in 1 to n loop wait until falling_edge(clk); end loop; end procedure;
    procedure pulse(signal s : out std_logic) is begin s <= '1'; tick; s <= '0'; end procedure;
  begin
    tick;
    assert state = NORMAL and rail_mask = "0111" report "start" severity failure;
    target_sev <= x"9"; pulse(target_valid);
    assert state = BACKUP and rail_mask = "1011" report "severity 9 -> BACKUP" severity failure;
    tick(11); assert state = ISOLATE and rail_mask = "0011" report "one step down" severity failure;
    tick(30); assert state = NORMAL report "back to NORMAL" severity failure;
    silent <= '1'; tick;
    assert state = SAFE and rail_mask = "0010" report "silent brain -> SAFE, comms stays on" severity failure;
    silent <= '0'; tick(20);
    pulse(alive); tick; pulse(alive); tick;
    assert state = SAFE report "two frames must not leave SAFE" severity failure;
    pulse(alive);
    assert state = WATCH report "three frames leave SAFE" severity failure;
    report "TB_PASS";
    finish;
  end process;
end;
