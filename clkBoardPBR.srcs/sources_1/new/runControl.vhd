---------------------------------------------------------------------------------
-- Company: INFN Napoli
--
-- File: run_control_fsm.vhd
-- File history:
--      0: 2021_11_23 : file creation
--      1: 2021_12_28: inserito busy da ZYNQ
--                     cosa fare se questo segnale e' sempre alto? inserire un comando di maschera da cpu?
--      3.1: 2022_08_13: inserito trigger da PPS
--                       cambiato uscita da busy_state
--                       cambiato uscita da trOr_state
--                       cambiato valore di busy_tr_i in busy_zynq_state
--
--
--      4: 2026_05_22: adapted for PBR experiment (M. Mese)
--                     fixed GTU_count CDC
-- Description:
--
-- run control for Clock Board (EUSO-SPB2/PBR)
--
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use IEEE.STD_LOGIC_MISC.ALL;
use work.utilsPkg.all;

-- trigger and busy signal must be already syncronized and high only for 1 clock cyle

entity run_control_fsm is
generic(
    extTrgNum : positive;
    zynqNum   : positive;
    gpsNum    : positive;
    N_gtu     : positive;
    nClkTick  : positive;
    nClkRst   : positive
);
port(
    reset           : in  std_logic;
    clock           : in  std_logic;
    gtuTick         : in  std_logic;
    fsmState        : out std_logic_vector(3 downto 0);
    trigger_in      : in  std_logic_vector(zynqNum-1 downto 0);
    busy_in         : in  std_logic_vector(zynqNum-1 downto 0);
    zynq_on         : in  std_logic_vector(zynqNum-1 downto 0);
    run_val         : in  std_logic;
    cmd_busy        : in  std_logic;
    release_busy    : in  std_logic;
    trigger_command : in  std_logic;
    trigger_ext     : in  std_logic_vector(extTrgNum-1 downto 0);
    triggerExtMask  : in  std_logic_vector(extTrgNum-1 downto 0);
    selfTrgEn       : in  std_logic;
    selfTrgIn       : in  std_logic;
    ppsTrgEn        : in  std_logic;
    PPS             : in  std_logic;
    ppsGate         : out std_logic;
    plToAxiSBusy    : in  std_logic;
    fifoFull        : in  std_logic;
    acqStatusIn     : in  std_logic;
    trigger_out     : out std_logic;
    busy            : out std_logic;
    reset_counters  : out std_logic;
    fifoRst         : out std_logic;
    tOutUnits       : in  std_logic_vector(15 downto 0);
    timeout         : out std_logic;
    timeoutFlag     : out std_logic_vector(zynqNum-1 downto 0);
    running         : out std_logic
);
end run_control_fsm;

architecture Behavioral of run_control_fsm is

type state_values is(
    idle_state,      -- default state, busy = '1'
    start_run_state, -- transition state
    wait_trg_state,  -- waiting for trigger
    trgOr_state,
    trg_cpu_state ,  -- trg_out = '1', transition state
    trg_ext_state,
    trg_PPS_state,
    busy_cpu_state,
    busy_zynq_state,
    busy_state       -- system is busy during run
);

function stateToSlv(s : state_values) return std_logic_vector is
begin
    case s is
        when idle_state       => return x"0";
        when start_run_state  => return x"1";
        when wait_trg_state   => return x"2";
        when trgOr_state      => return x"3";
        when trg_cpu_state    => return x"4";
        when trg_ext_state    => return x"5";
        when trg_PPS_state    => return x"6";
        when busy_cpu_state   => return x"7";
        when busy_zynq_state  => return x"8";
        when busy_state       => return x"9";
    end case;
end function;

signal pres_state,
       next_state       : state_values;

signal busy_i,
       trigger_out_i,
       busy_trg_i,
       busy_trg,
       reset_counters_i,
       busy_zynq,
       busy_s,
       triggerOr,
       triggerOutSig,
       runActiveSig,
       runActiveFF,
       runActiveFalling,
       runningSig,
       timeoutSig,
       fifoRstSig,
       tOutEn,
       tOutEnFF,
       tOutEnRise,
       tOutRst,
       busyZynqMng,
       mstrAcqStatus,
       firstPPSRecv     : std_logic;

signal extTrgMasked     : std_logic_vector(extTrgNum-1 downto 0);

signal fsmStateSig      : std_logic_vector(3 downto 0);

signal GTU_count        : unsigned(7 downto 0);

signal tOutTick         : unsigned(bitsNum(nClkTick)-1 downto 0);
signal tOutCnt          : unsigned(15 downto 0);
signal tOutExp          : std_logic;

signal idleCnt          : integer range 0 to nClkRst-1;

signal busyAndZynq,
       triggerAndZynq   : std_logic_vector(zynqNum-1 downto 0);

begin

busyAndZynq      <= busy_in and zynq_on;

busy_zynq        <= or_reduce(busyAndZynq);

fsmState         <= fsmStateSig;

triggerAndZynq   <= trigger_in and zynq_on;

triggerOr        <= or_reduce(triggerAndZynq);

extTrgMasked     <= trigger_ext and triggerExtMask;

trigger_out      <= triggerOutSig;

busy             <= busy_s or fifoFull;

runActiveSig     <= run_val and not timeoutSig;

runActiveFalling <= runActiveFF and not runActiveSig;

running          <= runningSig;

timeout          <= timeoutSig;

fifoRst          <= fifoRstSig;

mstrAcqStatus    <= acqStatusIn or not triggerExtMask(0);

busyZynqMng      <= '1' when pres_state = busy_zynq_state else '0';

reset_counters_i <= runActiveSig and not runningSig;

tOutEn           <= ((run_val and not runningSig) or busyZynqMng) and mstrAcqStatus;

tOutEnRise       <= tOutEn and not tOutEnFF;

tOutExp          <= '1' when tOutEn = '1' and timeoutSig = '0' and tOutCnt = 0 and tOutTick = 0 else '0';

ppsGate          <= firstPPSRecv;

runningProc: process(clock)
begin
    if rising_edge(clock) then
        if reset = '1' then
            runActiveFF  <= '0';
            runningSig   <= '0';
            firstPPSRecv <= '0';
        else
            runActiveFF <= runActiveSig;

            if runActiveSig = '0' then
                firstPPSRecv <= '0';
            elsif (PPS = '1' and busy_zynq = '0') or triggerExtMask(0) = '1' then
                firstPPSRecv <= '1';
            end if;

            if runActiveSig = '1' and busy_zynq = '0' and firstPPSRecv = '1' then
                runningSig <= '1';
            elsif runActiveFalling = '1' then
                runningSig <= '0';
            end if;
        end if;
    end if;
end process;

tOutCntProc: process(clock)
begin
    if rising_edge(clock) then
        if reset = '1' then
            timeoutSig  <= '0';
            tOutTick    <= to_unsigned(nClkTick-1, tOutTick'length);
            tOutCnt     <= (others => '0');
            timeoutFlag <= (others => '0');
            tOutEnFF    <= '0';
        else
            tOutEnFF <= tOutEn;

            if tOutEn = '0' or tOutExp = '1' then -- units * nClkTick cycles in total
                tOutTick <= to_unsigned(nClkTick-1, tOutTick'length);
                tOutCnt  <= unsigned(tOutUnits) - 1;
            elsif timeoutSig = '0' then
                if tOutTick = 0 then
                    tOutTick <= to_unsigned(nClkTick-1, tOutTick'length);
                    tOutCnt  <= tOutCnt - 1;
                else
                    tOutTick <= tOutTick - 1;
                end if;
            end if;

            if tOutExp = '1' then
                timeoutSig  <= '1';
                timeoutFlag <= busyAndZynq;
            elsif tOutEnRise = '1' then
                timeoutSig  <= '0';
                timeoutFlag <= (others => '0');
            end if;
        end if;
    end if;
end process;

fifoRstProc: process(clock)
begin
    if rising_edge(clock) then
        if reset = '1' then
            idleCnt    <= 0;
            fifoRstSig <= '1';
        elsif pres_state /= idle_state then
            idleCnt    <= 0;
            fifoRstSig <= '0';
        elsif idleCnt < nClkRst-1 then
            idleCnt    <= idleCnt + 1;
            fifoRstSig <= '1';
        else
            fifoRstSig <= '0';
        end if;
    end if;
end process;

SYNC_PROC: process(clock)
begin
    if rising_edge(clock) then
        if reset = '1' then
            busy_s         <= '0' ;
            triggerOutSig  <= '0' ;
            reset_counters <= '0' ;
            busy_trg       <= '0' ;
            fsmStateSig    <= (others => '0');
    
            pres_state     <= idle_state;
        else
            busy_s         <= busy_i ;
            triggerOutSig  <= trigger_out_i ;
            reset_counters <= reset_counters_i ;
            busy_trg       <= busy_trg_i ;
            fsmStateSig    <= stateToSlv(next_state);
    
            pres_state     <= next_state;
        end if;
    end if;
end process;

COMB_PROC: process(pres_state, triggerOr, busy_zynq,
                   runActiveSig, cmd_busy, trigger_command, selfTrgEn, selfTrgIn,
                   GTU_count, trigger_ext, PPS, firstPPSRecv, extTrgMasked, fifoFull, ppsTrgEn, plToAxiSBusy,
                   release_busy, mstrAcqStatus)
begin
    next_state <= pres_state;
    
    case pres_state is
        when idle_state =>
            if runActiveSig = '1' and firstPPSRecv = '1' then
                next_state <= start_run_state;
            else
                next_state <= idle_state;
            end if;

        when start_run_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif runActiveSig = '1' and cmd_busy = '1' then
                next_state <= busy_CPU_state;
            elsif runActiveSig = '1' and busy_zynq = '1' then
                next_state <= busy_zynq_state;
            else
                next_state <= wait_trg_state;
            end if;
        
        when wait_trg_state =>
            if runActiveSig = '0' then
                    next_state <= idle_state;
            elsif runActiveSig = '1' and busy_zynq = '1' then
                    next_state <= busy_zynq_state;
            elsif runActiveSig = '1' and mstrAcqStatus = '1' and triggerOr = '1' and fifoFull = '0' then
                    next_state <= trgOr_state;
            elsif runActiveSig = '1' and mstrAcqStatus = '1' and unsigned(extTrgMasked) /= 0 and fifoFull = '0' then
                    next_state <= trg_ext_state;
            elsif runActiveSig = '1' and mstrAcqStatus = '1' and trigger_command = '1' and fifoFull = '0' then
                    next_state <= trg_cpu_state;
            elsif runActiveSig = '1' and mstrAcqStatus = '1' and selfTrgEn = '1' and selfTrgIn = '1' and fifoFull = '0' then
                    next_state <= trg_cpu_state;
            elsif runActiveSig = '1' and mstrAcqStatus = '1' and PPS = '1' and ppsTrgEn = '1' and fifoFull = '0' then
                    next_state <= trg_PPS_state;
            elsif runActiveSig = '1' and cmd_busy = '1' then
                    next_state <= busy_CPU_state;
            else
                next_state <= wait_trg_state;
            end if;
        
        when trgOr_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif runActiveSig = '1' and cmd_busy = '1' then
                next_state <= busy_CPU_state;
            else
                next_state <= busy_state;
            end if;
        
        when trg_cpu_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif runActiveSig = '1' and cmd_busy = '1' then
                next_state <= busy_CPU_state;
            else
                next_state <= busy_state;
            end if;
        
        when trg_ext_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif runActiveSig = '1' and cmd_busy = '1' then
                next_state <= busy_CPU_state;
            else
                next_state <= busy_state;
            end if;
        
        when trg_PPS_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif runActiveSig = '1' and cmd_busy = '1' then
                next_state <= busy_CPU_state;
            else
                next_state <= busy_state;
            end if;
        
        when busy_CPU_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif cmd_busy = '0' then
                next_state <= wait_trg_state;
            else
                next_state <= busy_CPU_state;
            end if;
        
        when busy_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif release_busy = '1' then
                next_state <= wait_trg_state;
            elsif GTU_count = N_gtu-1 then
                next_state <= busy_zynq_state;
            else
                next_state <= busy_state;
            end if;
        
        when busy_zynq_state =>
            if runActiveSig = '0' then
                next_state <= idle_state;
            elsif release_busy = '1' then
                next_state <= wait_trg_state;
            elsif (busy_zynq = '0') and (plToAxiSBusy = '0') then
                next_state <= wait_trg_state;
            else
                next_state <= busy_zynq_state;
            end if;

        when others =>
            next_state <= idle_state;
        end case;
end process;
    
OUTPUT_DECODE: process(next_state)
begin
    if next_state = idle_state then
        busy_i           <= '1' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '0';
    
    elsif next_state = start_run_state then
        busy_i           <= '1' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '0';
    
    elsif next_state = wait_trg_state then
        busy_i           <= '0' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '0';
    
    elsif next_state = trg_PPS_state then
        busy_i           <= '0' ;
        trigger_out_i    <= '1' ;
        busy_trg_i       <= '0';
    
    elsif next_state = trg_ext_state then
        busy_i           <= '0' ;
        trigger_out_i    <= '1' ;
        busy_trg_i       <= '0';
    
    elsif next_state = trg_cpu_state then
        busy_i           <= '0' ;
        trigger_out_i    <= '1' ;
        busy_trg_i       <= '0';
    
    elsif next_state = trgOr_state then
        busy_i           <= '0' ;
        trigger_out_i    <= '1' ;
        busy_trg_i       <= '0';
    
    elsif next_state = busy_cpu_state then
        busy_i           <= '1' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '0';
    
    elsif next_state = busy_zynq_state then
        busy_i           <= '1' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '0';

    elsif next_state = busy_state then
        busy_i           <= '1' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '1';
    else
        busy_i           <= '1' ;
        trigger_out_i    <= '0' ;
        busy_trg_i       <= '0';
    end if;
end process;

-- after a trigger the system is in busy for N_GTU ( 1 < n_GTU < 128 )
-- reset = trigger_out
gtuCntProc: process(clock)
begin
    if rising_edge(clock) then
        if reset= '1' or triggerOutSig = '1' then
            GTU_count <= (others => '0');
        elsif gtuTick = '1' and busy_trg = '1' then -- the counter is enabled only if the trigger has been received from one of the zynq boards
            if GTU_count < N_gtu-1  then
                GTU_count <= GTU_count + 1;
            end if;
        end if;
    end if;
end process;

end Behavioral;