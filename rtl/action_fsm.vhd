library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.astra_pkg.all;

-- Levels 0..4 = NORMAL, WATCH, ISOLATE, BACKUP, SAFE. A higher severity takes effect at once.
-- Going down is one level at a time, after HOLD_CLKS without a new event.
-- A silent brain forces SAFE. SAFE is left only after 3 good brain frames.
entity action_fsm is
  generic (HOLD_CLKS : positive := 5_000_000);
  port (
    clk, rst      : in  std_logic;
    target_valid  : in  std_logic;
    target_sev    : in  std_logic_vector(3 downto 0);
    silent        : in  std_logic;
    alive         : in  std_logic;
    state         : out state_t;
    rail_mask     : out std_logic_vector(3 downto 0)
  );
end;

architecture rtl of action_fsm is
  constant GOOD_TO_LEAVE_SAFE : positive := 3;
  signal lvl  : natural range 0 to 4 := 0;
  signal hold : natural range 0 to HOLD_CLKS := 0;
  signal good : natural range 0 to GOOD_TO_LEAVE_SAFE := 0;
begin
  with lvl select state <=
    NORMAL  when 0,
    WATCH   when 1,
    ISOLATE when 2,
    BACKUP  when 3,
    SAFE    when others;

  with lvl select rail_mask <=
    "0111" when 0 | 1,
    "0011" when 2,
    "1011" when 3,
    "0010" when others;   -- SAFE: comms stays on, the satellite must remain contactable

  process (clk)
    variable nl : natural range 0 to 4;
    variable b  : natural range 0 to 4;
    variable ev : boolean;
    variable g  : natural range 0 to GOOD_TO_LEAVE_SAFE;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        lvl <= 0; hold <= 0; good <= 0;
      else
        nl := lvl;
        b  := level_of(to_integer(unsigned(target_sev)));
        ev := target_valid = '1' and b > 0;
        if silent = '1' and alive = '0' then
          nl := 4; good <= 0;
        else
          if ev then
            if b > nl then nl := b; end if;
            if b >= nl then hold <= HOLD_CLKS; end if;
          elsif hold > 0 then
            hold <= hold - 1;
          end if;

          if lvl = 4 then
            g := good;
            if alive = '1' and g < GOOD_TO_LEAVE_SAFE then g := g + 1; end if;
            if g >= GOOD_TO_LEAVE_SAFE and hold = 0 and not ev then
              nl := 1; good <= 0; hold <= HOLD_CLKS;
            else
              good <= g;
            end if;
          elsif lvl > 0 and hold = 0 and not ev then
            nl := lvl - 1;
            if nl > 0 then hold <= HOLD_CLKS; end if;
          end if;
        end if;
        lvl <= nl;
      end if;
    end if;
  end process;
end;
