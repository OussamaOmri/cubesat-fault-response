library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.astra_limits_pkg.all;

-- Simple checks on each telemetry sample, without any model:
--   value outside its limits -> severity 6
--   jump too large           -> severity 8
--   sensor stuck             -> severity 5
-- The limits come from healthy training data (astra_limits_pkg).
entity reflex_guard is
  generic (
    N_CH   : positive := LIMIT_MIN'length;
    G_MIN  : int_arr  := LIMIT_MIN;
    G_MAX  : int_arr  := LIMIT_MAX;
    G_STEP : int_arr  := MAX_STEP;
    G_RUN  : int_arr  := MAX_RUN               -- equal samples in a row that count as stuck; 0 = check off
  );
  port (
    clk, rst : in  std_logic;
    tel_ok   : in  std_logic;
    tel_ch   : in  std_logic_vector(7 downto 0);
    tel_val  : in  signed(15 downto 0);
    trip     : out std_logic;
    sev      : out std_logic_vector(3 downto 0)
  );
end;

architecture rtl of reflex_guard is
  type int_vec is array (0 to N_CH - 1) of integer range -32768 to 32767;
  type run_vec is array (0 to N_CH - 1) of natural range 0 to 255;
  signal last : int_vec := (others => 0);
  signal run  : run_vec := (others => 0);      -- 0 = no sample yet; else number of equal samples in a row
begin
  process (clk)
    variable ch, s, r : natural;
    variable v : integer;
  begin
    if rising_edge(clk) then
      trip <= '0';
      if rst = '1' then
        run <= (others => 0);
      elsif tel_ok = '1' and unsigned(tel_ch) < N_CH then
        ch := to_integer(unsigned(tel_ch));
        v  := to_integer(tel_val);
        s  := 0;
        r  := 1;
        if v < G_MIN(ch) or v > G_MAX(ch) then s := 6; end if;
        if run(ch) > 0 then
          if abs (v - last(ch)) > G_STEP(ch) then s := 8; end if;
          if v = last(ch) then
            if run(ch) < 255 then r := run(ch) + 1; else r := 255; end if;
          end if;
        end if;
        if G_RUN(ch) > 0 and r >= G_RUN(ch) and s < 5 then s := 5; end if;
        last(ch) <= v;
        run(ch)  <= r;
        if s > 0 then
          trip <= '1';
          sev  <= std_logic_vector(to_unsigned(s, 4));
        end if;
      end if;
    end if;
  end process;
end;
