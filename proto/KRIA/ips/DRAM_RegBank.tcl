# KR260 recipe: keep the register-bank configuration identical to Nexys A7.
set recipe_dir [file dirname [file normalize [info script]]]
source_kria_recipe [file join $recipe_dir .. .. Nexys_A7 ips DRAM_RegBank.tcl]
