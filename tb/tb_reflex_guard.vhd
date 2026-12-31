library ieee;
use std.env.finish;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Limit, jump and stuck checks on channel 0: limits 0..1000, step 100, stuck after 4 equal samples.
entity tb_reflex_guard is end;

architecture sim of tb_reflex_guard is
  signal clk : std_logic := '0';
  signal tel_ok, trip : std_logic := '0';
  signal tel_val : signed(15 downto 0) := (others => '0');
  signal sev : std_logic_vector(3 downto 0);
begin
  clk <= not clk after 5 ns;

  dut : entity work.reflex_guard
    generic map (N_CH => 1, G_MIN => (0 => 0), G_MAX => (0 => 1000), G_STEP => (0 => 100), G_RUN => (0 => 4))
    port map (clk => clk, rst => '0', tel_ok => tel_ok, tel_ch => x"00", tel_val => tel_val, trip => trip, sev => sev);

  stim : process
    procedure sample(v : integer; want : natural) is         -- want = 0: no trip
    begin
      wait until falling_edge(clk);
      tel_val <= to_signed(v, 16); tel_ok <= '1';
      wait until falling_edge(clk);
      tel_ok <= '0';
      assert (want = 0 and trip = '0') or (trip = '1' and to_integer(unsigned(sev)) = want)
        report "sample " & integer'image(v) & ": expected severity " & integer'image(want) severity failure;
    end procedure;
  begin
    sample(950, 0); sample(1000, 0);                         -- the limit itself is allowed
    sample(1020, 6);                                         -- above the limit
    sample(800, 8);                                          -- jump
    sample(800, 0); sample(800, 0); sample(800, 5);          -- fourth equal sample: stuck
    report "TB_PASS";
    finish;
  end process;
end;
