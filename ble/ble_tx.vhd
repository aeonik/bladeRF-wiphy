-- One host trigger plays one non-connectable advertising PDU. The ROM
-- contains the complete Gaussian-shaped waveform at four samples per bit.
library ieee;
use ieee.std_logic_1164.all;
use work.ble_beacon_rom.all;

entity ble_tx is
    port (
        clk, reset, trigger, sample_tick : in std_logic;
        ready : out std_logic;
        sample_iq : out std_logic_vector(23 downto 0)
    );
end entity;

architecture rtl of ble_tx is
    signal index : natural range beacon'range;
    signal playing : boolean := false;
begin
    ready <= '0' when playing else '1';
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                index <= 0;
                playing <= false;
                sample_iq <= (others => '0');
            elsif not playing and trigger = '1' then
                index <= 0;
                playing <= true;
            elsif sample_tick = '1' then
                if playing then
                    sample_iq <= beacon(index);
                    if index = beacon'high then
                        playing <= false;
                    else
                        index <= index + 1;
                    end if;
                else
                    sample_iq <= (others => '0');
                end if;
            end if;
        end if;
    end process;
end architecture;
