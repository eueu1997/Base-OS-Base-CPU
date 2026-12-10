// -----------------------------------------------------------------------------
// Class       : ahb_lite_sequencer
// File        : ahb_lite_sequencer.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Provides sequence items to the AHB-Lite driver.
// -----------------------------------------------------------------------------
class ahb_lite_sequencer extends uvm_sequencer #(ahb_lite_item);
  `uvm_component_utils(ahb_lite_sequencer)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass