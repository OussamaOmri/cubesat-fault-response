library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Takes the higher severity of the guard and the model.
-- Each one is remembered for WINDOW_CLKS. A weaker guard trip does not replace a stronger one that is still remembered.
-- The model counts only if severity >= 8 and risk >= 128; a newer assessment without alert cancels the old alert.
entity arbiter is
  generic (WINDOW_CLKS : positive := 500_000_000);   -- 5 s at 100 MHz
  port (
    clk, rst     : in  std_logic;
    guard_trip   : in  std_logic;
    guard_sev    : in  std_logic_vector(3 downto 0);
    assess_valid : in  std_logic;
    assess_sev   : in  std_logic_vector(3 downto 0);
    assess_risk  : in  std_logic_vector(7 downto 0);
    target_valid : out std_logic;
    target_sev   : out std_logic_vector(3 downto 0)
  );
end;

architecture rtl of arbiter is
  signal g_sev, m_sev : unsigned(3 downto 0) := (others => '0');
  signal g_cnt, m_cnt : natural range 0 to WINDOW_CLKS := 0;
  signal g_now, m_now : unsigned(3 downto 0);
begin
  g_now <= g_sev when g_cnt > 0 else x"0";
  m_now <= m_sev when m_cnt > 0 else x"0";
  target_sev <= std_logic_vector(g_now) when g_now > m_now else std_logic_vector(m_now);

  process (clk)
    variable alert : boolean;
  begin
    if rising_edge(clk) then
      target_valid <= '0';
      if g_cnt > 0 then g_cnt <= g_cnt - 1; end if;
      if m_cnt > 0 then m_cnt <= m_cnt - 1; end if;
      alert := assess_valid = '1' and unsigned(assess_sev) >= 8 and unsigned(assess_risk) >= 128;
      if rst = '1' then
        g_cnt <= 0; m_cnt <= 0;
      else
        if guard_trip = '1' then
          if g_cnt = 0 or unsigned(guard_sev) >= g_sev then
            g_sev <= unsigned(guard_sev); g_cnt <= WINDOW_CLKS;
          end if;
          target_valid <= '1';
        end if;
        if alert then
          m_sev <= unsigned(assess_sev); m_cnt <= WINDOW_CLKS;
          target_valid <= '1';
        elsif assess_valid = '1' then
          m_cnt <= 0;
        end if;
      end if;
    end if;
  end process;
end;
