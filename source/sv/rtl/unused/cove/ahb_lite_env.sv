// -----------------------------------------------------------------------------
// Class       : ahb_lite_env
// File        : ahb_lite_env.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Connects the AHB-Lite agent, scoreboard, and coverage collector.
// -----------------------------------------------------------------------------
class ahb_lite_env extends uvm_env;
  `uvm_component_utils(ahb_lite_env)

  ahb_lite_agent      agent;
  ahb_lite_scoreboard scoreboard;
  ahb_lite_coverage   coverage;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent      = ahb_lite_agent::type_id::create("agent", this);
    scoreboard = ahb_lite_scoreboard::type_id::create("scoreboard", this);
    coverage   = ahb_lite_coverage::type_id::create("coverage", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    agent.monitor.item_collected_port.connect(scoreboard.analysis_export);
    agent.monitor.item_collected_port.connect(coverage.analysis_export);
  endfunction
endclass