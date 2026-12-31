library ieee;
use ieee.std_logic_1164.all;
use work.astra_pkg.all;

-- Waits for the start byte, then collects 3 data bytes and the CRC. ok is a one-clock pulse for a correct frame.
-- A frame that stops half-way is dropped after IDLE_CLKS without a byte.
entity frame_parser is
  generic (SOF : std_logic_vector(7 downto 0); IDLE_CLKS : positive := 4000);
  port (
    clk, rst   : in  std_logic;
    byte_in    : in  std_logic_vector(7 downto 0);
    byte_valid : in  std_logic;
    ok         : out std_logic;
    payload    : out std_logic_vector(23 downto 0)   -- first data byte in 23..16
  );
end;

architecture rtl of frame_parser is
  signal busy : boolean := false;
  signal n    : natural range 0 to 3 := 0;
  signal crc  : std_logic_vector(7 downto 0) := x"00";
  signal sh   : std_logic_vector(23 downto 0) := (others => '0');
  signal idle : natural range 0 to IDLE_CLKS := 0;
begin
  process (clk)
  begin
    if rising_edge(clk) then
      ok <= '0';
      if rst = '1' then
        busy <= false;
      elsif byte_valid = '1' then
        idle <= 0;
        if not busy then
          if byte_in = SOF then busy <= true; n <= 0; crc <= x"00"; end if;
        elsif n < 3 then
          sh  <= sh(15 downto 0) & byte_in;
          crc <= crc8_update(crc, byte_in);
          n   <= n + 1;
        else
          busy <= false;
          if byte_in = crc then ok <= '1'; payload <= sh; end if;
        end if;
      elsif busy then
        if idle = IDLE_CLKS then busy <= false; else idle <= idle + 1; end if;
      end if;
    end if;
  end process;
end;
