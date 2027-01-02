# AMD proprietary branch

This is a replica of the AMD-provided examples. They are handy for:
- ✅ familiarization with the problem, i.e. the establishment of a solid baseline, the **`ground truth`** that draws its authority from this proven, industrial-strength, big-name IP stack.

- ✅ creation of a robust set of test procedures that can be applied to the opensource variant that is to be developed.

- ✅ gathering the general knowledge of **WHAT IS NEEDED** and **WHAT TO EXPECT** in the course of developing the opensource stack.

### Build

In a design folder, `generate-xpr.bat` (Windows) or `vivado -mode batch -source <design>.amd.tcl` recreates the Vivado project in `xbuild.Vivado-v2024.2/`, replacing the committed one. Then open the `.xpr` and run synthesis, implementation and the bitstream.

The projects and their PCIE IP (`ip/pcie_7x_0.xci`) come from Vivado 2024.2. A newer Vivado (the rest of openPCIE uses 2026.2) marks the IP locked until it is upgraded: **Reports > Report IP Status > Upgrade Selected**, or `upgrade_ip [get_ips]` in the Tcl console.

------
#### End-of-Document


 
