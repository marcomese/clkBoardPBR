library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_trgFlagBuilder is
end tb_trgFlagBuilder;

architecture Behavioral of tb_trgFlagBuilder is

constant clkPeriod     : time     := 10 ns;
constant trgNum        : integer  := 4;
constant extTrgNum     : positive := 2;
constant gpsNum        : positive := 2;
constant nGtu          : positive := 4;    -- busy length after a trigger, in GTUs
constant nClkTick      : positive := 100;  -- clock cycles per timeout unit
constant nClkRst       : positive := 32;
constant sigWidth      : positive := 10;
constant gateClk       : natural  := 100;  -- flags gate in clock cycles (1 us at 100 MHz)

signal clk             : std_logic := '1';
signal rst             : std_logic := '1';
signal running         : std_logic := '0';
signal trgIn           : std_logic_vector(trgNum-1 downto 0) := (others => '0');
signal gateWidth       : std_logic_vector(15 downto 0) := std_logic_vector(to_unsigned(gateClk, 16));
signal ready           : std_logic := '0';
signal triggerFlags    : std_logic_vector(trgNum-1 downto 0) := (others => '0');
signal gtuTick         : std_logic := '0';
signal fsmState        : std_logic_vector(3 downto 0) := (others => '0');
signal trigger_in      : std_logic_vector(trgNum-1 downto 0) := (others => '0');
signal trgExtended     : std_logic_vector(trgNum-1 downto 0) := (others => '0');
signal busy_in         : std_logic_vector(trgNum-1 downto 0) := (others => '0');
signal zynq_on         : std_logic_vector(trgNum-1 downto 0) := (others => '0');
signal run_val         : std_logic := '0';
signal cmd_busy        : std_logic := '0';
signal release_busy    : std_logic := '0';
signal trigger_command : std_logic := '0';
signal trigger_ext     : std_logic_vector(extTrgNum-1 downto 0) := (others => '0');
signal triggerExtMask  : std_logic_vector(extTrgNum-1 downto 0) := (others => '0');
signal selfTrgEn       : std_logic := '0';
signal selfTrgIn       : std_logic := '0';
signal ppsTrgEn        : std_logic := '0';
signal PPS             : std_logic := '0';
signal plToAxiSBusy    : std_logic := '0';
signal fifoFull        : std_logic := '0';
signal acqStatusIn     : std_logic := '1';
signal tOutUnits       : std_logic_vector(15 downto 0) := std_logic_vector(to_unsigned(10, 16));
signal trigger_out     : std_logic := '0';
signal busy            : std_logic := '0';
signal reset_counters  : std_logic := '0';
signal fifoRst         : std_logic;
signal timeout         : std_logic;
signal timeoutFlag     : std_logic_vector(trgNum-1 downto 0);

begin

stimProc: process
begin
    wait until rst = '0';
    wait for clkPeriod;

    run_val <= '1';
    zynq_on <= "1111";
    wait for clkPeriod*5;

    trigger_in <= "0100";
    wait for clkPeriod;
    trigger_in <= "0000";
    wait for clkPeriod*10;
    trigger_in <= "0001";
    wait for clkPeriod;
    trigger_in <= "0000";
    wait for clkPeriod*5;
    trigger_in <= "0010";
    wait for clkPeriod;
    trigger_in <= "0000";

    wait;
end process;

rst <= '0' after clkPeriod*5;

clk <= not clk after clkPeriod/2;

trgFlagBuilderInst: entity work.trgFlagBuilder
generic map(
    trgNum       => trgNum
)
port map(
    clk          => clk,
    rst          => rst,
    running      => running,
    trg_out      => trigger_out,
    trgIn        => trgExtended,
    gateWidth    => gateWidth,
    ready        => ready,
    triggerFlags => triggerFlags
);

pulseExtInst: entity work.pulseExtender
generic map(
    sigWidth => sigWidth,
    sigNum   => trgNum
)
port map(
    clk    => clk,
    rst    => rst,
    sigIn  => trigger_in,
    sigOut => trgExtended
);

runCtrlInst: entity work.run_control_fsm
generic map(
    extTrgNum => extTrgNum,
    zynqNum   => trgNum,
    gpsNum    => gpsNum,
    N_gtu     => nGtu,
    nClkTick  => nClkTick,
    nClkRst   => nClkRst
)
port map(
    reset           => rst,
    clock           => clk,
    gtuTick         => gtuTick,
    fsmState        => fsmState,
    trigger_in      => trigger_in,
    busy_in         => busy_in,
    zynq_on         => zynq_on,
    run_val         => run_val,
    cmd_busy        => cmd_busy,
    release_busy    => release_busy,
    trigger_command => trigger_command,
    trigger_ext     => trigger_ext,
    triggerExtMask  => triggerExtMask,
    selfTrgEn       => selfTrgEn,
    selfTrgIn       => selfTrgIn,
    ppsTrgEn        => ppsTrgEn,
    PPS             => PPS,
    plToAxiSBusy    => plToAxiSBusy,
    fifoFull        => fifoFull,
    acqStatusIn     => acqStatusIn,
    trigger_out     => trigger_out,
    busy            => busy,
    reset_counters  => reset_counters,
    fifoRst         => fifoRst,
    tOutUnits       => tOutUnits,
    timeout         => timeout,
    timeoutFlag     => timeoutFlag,
    running         => running
);

end Behavioral;
