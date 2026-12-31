library ieee;
use std.env.finish;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The higher severity wins; a weak guard trip cannot hide a strong one; a healthy assessment cancels the alert.
entity tb_arbiter is end;

architecture sim of tb_arbiter is
  signal clk : std_logic := '0';
  signal guard_trip, assess_valid, target_valid : std_logic := '0';
  signal guard_sev, assess_sev, target_sev : std_logic_vector(3 downto 0) := x"0";
begin
  clk <= not clk after 5 ns;

  dut : entity work.arbiter generic map (WINDOW_CLKS => 20)
    port map (clk => clk, rst => '0', guard_trip => guard_trip, guard_sev => guard_sev, assess_valid => assess_valid,
              assess_sev => assess_sev, assess_risk => x"C8", target_valid => target_valid, target_sev => target_sev);

  stim : process
    procedure guard(s : natural; want : natural) is
    begin
      wait until falling_edge(clk);
      guard_sev <= std_logic_vector(to_unsigned(s, 4)); guard_trip <= '1';
      wait until falling_edge(clk);
      guard_trip <= '0';
      assert target_valid = '1' and to_integer(unsigned(target_sev)) = want
        report "guard " & integer'image(s) severity failure;
    end procedure;
    procedure model(s : natural) is
    begin
      wait until falling_edge(clk);
      assess_sev <= std_logic_vector(to_unsigned(s, 4)); assess_valid <= '1';
      wait until falling_edge(clk);
      assess_valid <= '0';
    end procedure;
  begin
    guard(5, 5);
    model(10); assert target_valid = '1' and target_sev = x"A" report "model wins over 5" severity failure;
    guard(8, 10);                                          -- guard 8 < model 10
    model(0); assert target_valid = '0' report "healthy assessment is no event" severity failure;
    guard(5, 8);                                           -- the older 8 is still remembered, the alert is cancelled
    wait for 300 ns;                                       -- window over
    guard(5, 5);
    report "TB_PASS";
    finish;
  end process;
end;
