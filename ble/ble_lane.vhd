-- One of four sampling phases for the fixed-rate LE 1M receiver.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ble_lane is
    port (
        clk, reset, strobe, symbol : in std_logic;
        word_index : in natural range 0 to 9;
        word_data : out std_logic_vector(31 downto 0);
        pdu_size : out natural range 0 to 39;
        frame_valid : out std_logic
    );
end entity;

architecture rtl of ble_lane is
    type state_t is (search, receive_pdu, receive_crc);
    signal state : state_t := search;
    signal history : std_logic_vector(31 downto 0);
    signal whitening : unsigned(6 downto 0);
    signal crc : unsigned(23 downto 0);
    signal crc_index : natural range 0 to 23;
    signal crc_ok : boolean;
    signal bit_index : natural range 0 to 7;
    signal byte_index : natural range 0 to 38;
    signal octet : std_logic_vector(7 downto 0);
    type bytes_t is array (0 to 39) of std_logic_vector(7 downto 0);
    signal data : bytes_t;
    signal size : natural range 0 to 39;
begin
    pdu_size <= size;
    lanes : for i in 0 to 3 generate
        word_data(8*i+7 downto 8*i) <= data(word_index*4+i)
            when word_index*4+i < size else x"00";
    end generate;

    process(clk)
        variable plain, feedback : std_logic;
        variable new_byte : std_logic_vector(7 downto 0);
        variable next_crc : unsigned(23 downto 0);
        variable length : natural range 0 to 255;
    begin
        if rising_edge(clk) then
            frame_valid <= '0';
            if reset = '1' then
                state <= search;
                history <= (others => '0');
                size <= 0;
            elsif strobe = '1' then
                if state = search then
                    history <= symbol & history(31 downto 1);
                    if (symbol & history(31 downto 1)) = x"8E89BED6" then
                        whitening <= to_unsigned(64+37, 7);
                        crc <= x"555555";
                        bit_index <= 0;
                        byte_index <= 0;
                        size <= 0;
                        state <= receive_pdu;
                    end if;
                else
                    plain := symbol xor whitening(0);
                    whitening <= shift_right(whitening, 1);
                    if whitening(0) = '1' then
                        whitening <= shift_right(whitening, 1) xor "1000100";
                    end if;
                    if state = receive_pdu then
                        feedback := crc(23) xor plain;
                        next_crc := shift_left(crc, 1);
                        if feedback = '1' then
                            next_crc := next_crc xor x"00065B";
                        end if;
                        crc <= next_crc;
                        new_byte := plain & octet(7 downto 1);
                        octet <= new_byte;
                        if bit_index = 7 then
                            data(byte_index) <= new_byte;
                            bit_index <= 0;
                            if byte_index = 0 and unsigned(new_byte(3 downto 0)) > 6 then
                                state <= search;
                            elsif byte_index = 1 then
                                length := to_integer(unsigned(new_byte));
                                if length < 6 or length > 37 then
                                    state <= search;
                                else
                                    size <= length + 2;
                                    byte_index <= 2;
                                end if;
                            elsif byte_index + 1 = size then
                                crc_index <= 0;
                                crc_ok <= true;
                                state <= receive_crc;
                            else
                                byte_index <= byte_index + 1;
                            end if;
                        else
                            bit_index <= bit_index + 1;
                        end if;
                    else
                        crc_ok <= crc_ok and plain = crc(23);
                        crc <= shift_left(crc, 1);
                        if crc_index = 23 then
                            if crc_ok and plain = crc(23) then
                                frame_valid <= '1';
                            end if;
                            state <= search;
                            history <= (others => '0');
                        else
                            crc_index <= crc_index + 1;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
