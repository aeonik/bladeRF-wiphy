library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.ble_beacon_rom.all;

entity ble37_tb is end entity;
architecture test of ble37_tb is
    signal clk, reset, trigger, tick : std_logic := '0';
    signal ready, fifo_ready, valid, sop, eop : std_logic := '1';
    signal tx_iq : std_logic_vector(23 downto 0);
    signal word : std_logic_vector(31 downto 0);
    signal si, sq, fi, fq : signed(11 downto 0);
    signal loopback : boolean := true;
begin
    clk <= not clk after 5 ns;
    tx : entity work.ble_tx port map (clk, reset, trigger, tick, ready, tx_iq);
    si <= signed(tx_iq(23 downto 12)) when loopback else fi;
    sq <= signed(tx_iq(11 downto 0)) when loopback else fq;
    rx : entity work.ble_rx port map (clk, reset, tick, si, sq, fifo_ready, sop, eop, valid, word);

    process
        file iq : text open read_mode is "input.txt";
        variable row : line;
        variable i, q, space : integer;
        procedure sample is
        begin
            tick <= '1';
            wait until falling_edge(clk);
            tick <= '0';
            wait until falling_edge(clk);
        end procedure;
    begin
        reset <= '1';
        wait until falling_edge(clk);
        reset <= '0';
        trigger <= '1';
        wait until falling_edge(clk);
        trigger <= '0';
        assert ready = '0' severity failure;
        for n in 0 to beacon'length + 10 loop
            sample;
        end loop;
        assert ready = '1' and tx_iq = x"000000" severity failure;
        loopback <= false;
        while not endfile(iq) loop
            readline(iq, row);
            read(row, i);
            read(row, q);
            read(row, space);
            fi <= to_signed(i, 12);
            fq <= to_signed(q, 12);
            if space = 0 then fifo_ready <= '0'; else fifo_ready <= '1'; end if;
            sample;
        end loop;
        wait for 200 ns;
        std.env.finish;
    end process;

    process(clk)
        file output : text open write_mode is "output.txt";
        variable row : line;
    begin
        if rising_edge(clk) and valid = '1' then
            write(row, sop);
            write(row, eop);
            write(row, ' ');
            hwrite(row, word);
            writeline(output, row);
        end if;
    end process;
end architecture;
