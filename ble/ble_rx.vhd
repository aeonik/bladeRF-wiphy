-- LE 1M, 4 Msamples/s. A one-symbol differential detector measures the sign
-- of the frequency deviation. Try all four sample phases through the CRC.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ble_rx is
    port (
        clk, reset, sample_valid : in std_logic;
        sample_i, sample_q : in signed(11 downto 0);
        packet_ready : in std_logic;
        sop, eop, valid : out std_logic;
        word : out std_logic_vector(31 downto 0)
    );
end entity;

architecture rtl of ble_rx is
    type samples_t is array (0 to 3) of signed(11 downto 0);
    signal old_i, old_q : samples_t;
    signal iq, qi : signed(23 downto 0);
    signal phase : unsigned(1 downto 0);
    signal product_phase : unsigned(1 downto 0);
    signal product_valid, symbol : std_logic;
    signal strobe, frame_valid : std_logic_vector(3 downto 0);
    type sizes_t is array (0 to 3) of natural range 0 to 39;
    type words_t is array (0 to 3) of std_logic_vector(31 downto 0);
    signal sizes : sizes_t;
    signal words : words_t;
    signal selected : natural range 0 to 3;
    signal word_index, last_word : natural range 0 to 9;
    signal sending : boolean;
    signal guard_samples : natural range 0 to 4;
begin
    process(clk)
    begin
        if rising_edge(clk) then
            product_valid <= sample_valid;
            if reset = '1' then
                phase <= (others => '0');
                old_i <= (others => (others => '0'));
                old_q <= (others => (others => '0'));
                product_valid <= '0';
            elsif sample_valid = '1' then
                iq <= old_i(3) * sample_q;
                qi <= old_q(3) * sample_i;
                old_i <= sample_i & old_i(0 to 2);
                old_q <= sample_q & old_q(0 to 2);
                product_phase <= phase;
                phase <= phase + 1;
            end if;
        end if;
    end process;

    symbol <= '1' when iq > qi else '0';
    phases : for i in 0 to 3 generate
        strobe(i) <= product_valid when product_phase = i else '0';
        detector : entity work.ble_lane port map (
            clk, reset, strobe(i), symbol, word_index, words(i), sizes(i), frame_valid(i)
        );
    end generate;

    -- Packet FIFO ready reserves space for the entire (at most 11-word)
    -- record. If it is full at acquisition completion, drop that packet.
    process(clk)
    begin
        if rising_edge(clk) then
            valid <= '0';
            sop <= '0';
            eop <= '0';
            if reset = '1' then
                sending <= false;
                guard_samples <= 0;
                word_index <= 0;
            else
                if sample_valid = '1' and guard_samples > 0 then
                    guard_samples <= guard_samples - 1;
                end if;
                if sending then
                    valid <= '1';
                    word <= words(selected);
                    if word_index = last_word then
                        eop <= '1';
                        sending <= false;
                    else
                        word_index <= word_index + 1;
                    end if;
                elsif guard_samples = 0 then
                    for i in 0 to 3 loop
                        if frame_valid(i) = '1' then
                            guard_samples <= 4;
                            if packet_ready = '1' then
                                selected <= i;
                                -- Magic, format version/channel, PDU size in octets.
                                word <= x"424C25" & std_logic_vector(to_unsigned(sizes(i), 8));
                                sop <= '1';
                                valid <= '1';
                                word_index <= 0;
                                last_word <= (sizes(i)-1)/4;
                                sending <= true;
                            end if;
                            exit;
                        end if;
                    end loop;
                end if;
            end if;
        end if;
    end process;
end architecture;
