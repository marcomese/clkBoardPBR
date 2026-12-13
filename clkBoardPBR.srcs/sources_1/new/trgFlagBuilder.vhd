---------------------------------------------------------------------------------
-- Company: INFN Napoli
--
-- File: trgFlagBuilder.vhd
-- File history:
--      0: 2026_05_22: adapted for PBR experiment (M. Mese)
-- 
-- Description: 
--
-- trgFlagBuilder for Clock Board (EUSO-SPB2/PBR)
--
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use IEEE.STD_LOGIC_MISC.ALL;

entity trgFlagBuilder is
generic(
    trgNum         : positive
);
port(
    clk          : in  std_logic;
    rst          : in  std_logic;
    running      : in  std_logic;
    trg_out      : in  std_logic;
    trgIn        : in  std_logic_vector(trgNum-1 downto 0);
    gateWidth    : in  std_logic_vector(15 downto 0);
    ready        : out std_logic;
    triggerFlags : out std_logic_vector(trgNum-1 downto 0)
);
end trgFlagBuilder;

architecture Behavioral of trgFlagBuilder is

signal flagSREn,
       gateCntEnd   : std_logic;

signal trgFFSR      : std_logic_vector(trgNum-1 downto 0);

signal flagsGateCnt : unsigned(16 downto 0); -- MSB overflow reset

begin

gateCntEnd <= flagsGateCnt(flagsGateCnt'left);

trgFlagReg: process(clk, rst)
begin
    if rising_edge(clk) then
        ready <= '0';

        if rst = '1' then
            flagSREn     <= '0';
            trgFFSR      <= (others => '0');
            triggerFlags <= (others => '0');
            flagsGateCnt <= (others => '0');
            ready        <= '0';
        elsif running = '1' and trg_out = '1' then
            flagSREn     <= '1';
            trgFFSR      <= trgIn;
            flagsGateCnt <= '0' & unsigned(gateWidth)-1;
        elsif gateCntEnd = '1' then
            flagSREn     <= '0';
            trgFFSR      <= (others => '0');
            triggerFlags <= trgFFSR;
            flagsGateCnt <= (others => '0');
            ready        <= '1';
        elsif flagSREn = '1' then
            flagsGateCnt <= flagsGateCnt - 1;

            for i in 0 to trgNum-1 loop
                if trgIn(i) = '1' then
                    trgFFSR(i) <= '1';
                end if;
            end loop;
        end if;
    end if;
end process;

end Behavioral;
