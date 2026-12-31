library ieee;
use ieee.std_logic_1164.all;

-- Frames are 5 bytes: start byte, 3 data bytes, CRC-8 of the data bytes.
--   brain:     A5  type (1 assessment, 2 heartbeat)  severity  risk  crc
--   telemetry: C3  channel  value high  value low  crc
package astra_pkg is
  constant SOF_BRAIN : std_logic_vector(7 downto 0) := x"A5";
  constant SOF_TELEM : std_logic_vector(7 downto 0) := x"C3";

  type state_t is (NORMAL, WATCH, ISOLATE, BACKUP, SAFE);

  function crc8_update(crc, data : std_logic_vector(7 downto 0)) return std_logic_vector;
  function level_of(sev : natural) return natural;   -- severity 0, 1-3, 4-7, 8-11, 12-15 -> level 0 to 4
end package;

package body astra_pkg is
  function crc8_update(crc, data : std_logic_vector(7 downto 0)) return std_logic_vector is
    variable c : std_logic_vector(7 downto 0) := crc xor data;
  begin
    for i in 0 to 7 loop
      if c(7) = '1' then
        c := (c(6 downto 0) & '0') xor x"07";
      else
        c := c(6 downto 0) & '0';
      end if;
    end loop;
    return c;
  end function;

  function level_of(sev : natural) return natural is
  begin
    if sev = 0 then return 0;
    elsif sev <= 3 then return 1;
    elsif sev <= 7 then return 2;
    elsif sev <= 11 then return 3;
    else return 4;
    end if;
  end function;
end package body;
