`include "five_stage_defines.svh"

module proj_datapath (

	output logic [31:0] 	dcInstOut,
	output logic 		dpBrEq,
	output logic 		dpBrLt,

	input  logic [2:0] 	dpImmSel,
	input  logic 		dpRegWEn,
	input  logic 		dpMemRW,
	input  logic 		dpBSel,
	input  logic 		dpASel,
	input  logic 		dpPcSel,
	input  logic 		dpBrUnsigned,
	input  logic [3:0] 	dpALUSel,
	input  logic [1:0] 	dpWBSel,
	input  logic [2:0] 	dpLoadType,
	input  logic [1:0] 	dpStoreType,
	input  logic 		clk,
	input  logic 		rst

);

	logic 					isCompressed;
	logic [`BASE_INST_WIDTH-1:0] 		dcInstIn32bit;
	logic [31:0] 				pcOut, pcIn, pcPlus4, dpInstruction;

	//Register files wires
	logic [`RV_RF_WIDTH-1:0] 		rfDataOut1, rfDataOut2;
	logic [`RV_RF_WIDTH-1:0] 		rfDataIn;
	logic [$clog2(`RV_RF_WIDTH)-1:0] 	rfReadAddr1, rfReadAddr2, rfWriteAddr;
	logic 					rfWriteEn;
	logic [4:0] 				rd, rs1, rs2;

	//ALU wires
	logic signed [`ALU_SRC_WIDTH-1:0] 	aluResult;
	logic [4:0] 				aluSelect;

	//data memory wires
	logic [`RV_DMEM_WIDTH-1:0] 		dmDataOut;
	logic [`RV_DMEM_WIDTH-1:0] 		dmDataIn;
	logic 					dmWriteEn;

	//Imm generator wires
	logic [`IMM_GEN_WIDTH-1:0] 		igImmOut;

	//IF/ID register wires
	logic [31:0] 				ifidInstOut, ifidPcOut, ifidPcPlus4;

	//Id/Ex register wires
	logic  					idexMemRW, idexRegWEn, idexBSel, idexASel, idexBrUnsigned, idexPcSel;
	logic [2:0] 				idexImmSel, idexLoadType;
	logic [3:0] 				idexALUSel;
	logic [1:0] 				idexWBSel, idexStoreType;
	logic [31:0] 				idexPcPlus4, idexPcOut, idexInstOut, idexRfDataOut2, idexRfDataOut1;

	//Ex/Mem register wires
	logic  					exmemMemRW, exmemRegWEn;
	logic [2:0] 				exmemLoadType;
	logic [1:0] 				exmemWBSel, exmemStoreType;
	logic [31:0] 				exmemPcPlus4, exmemPcOut, exmemInstOut, exmemRfDataOut2, exmemAluResult;

	//Mem/Wb register wires
	logic 					memwbRegWEn;
	logic [31:0] 				memwbFinalWb, memwbInstOut, memwbPcOut;

	//forwarding unit wires
	logic 					fuFwdMuxF, fuFwdMuxG;
	logic [1:0] 				fuFwdMuxE, fuFwdMuxD, fuFwdMuxC, fuFwdMuxB, fuFwdMuxA;

	//hazard detection unit wires
	logic 					hdStall, hdFlush, hdFlushForced;

	//Branch Controller wires
	logic 					cujPcSel;

	//PC wires
	logic 					newPcSel;
	logic [31:0] 				finalWb;
	logic [`PC_WIDTH-1:0] 			finalPc; 

	//Mux before PC
	assign finalPc = newPcSel ? aluResult : pcPlus4;

/////////////////////////////////////////////////////////////////////////////////////////////
////////////                         PROGRAM COUNTER                        /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	proj_pcAdder adder(.pcPlus4(pcPlus4), .adderIn (pcOut), .pcIsCompressed(isCompressed));

	proj_programCounter pc(	.pcOut(pcOut), 
				.clk(clk), 
				.rst(rst), 
				.pcIn((hdStall ? pcOut : finalPc)));

/////////////////////////////////////////////////////////////////////////////////////////////
///////////////                     INSTRUCTION MEMORY                      /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	proj_instructionMemory imem(	.imAddress(pcOut), 
					.imInstruction(dpInstruction));

	//check if instruction is compressed
	assign isCompressed = ((dpInstruction[1:0] == 2'b11) ? 0 : 1);	

//==========================//
// IF/ID Pipeline Register
//==========================//
	
	logic [95:0] muxOutIfidReg;

	// mux to select either send inst in register, or stall or nop
	proj_mux4x1 #(96) ifidRegMux (	.muxOut(muxOutIfidReg), 
					.muxIn1({pcPlus4, pcOut, dpInstruction}), 
					.muxIn2({ifidPcPlus4, ifidPcOut, ifidInstOut}), 
					.muxIn3({pcPlus4, pcOut, 32'h0000033}), 
					.muxIn4({pcPlus4, pcOut, 32'h0000033}), 
					.muxSel({hdFlush,hdStall}));

	register_async_rst #(96) ifidReg_1 (	.din(muxOutIfidReg), 
						.clk(clk), 
						.rst_l(rst), 
						.dout({ifidPcPlus4, ifidPcOut, ifidInstOut}));

/////////////////////////////////////////////////////////////////////////////////////////////
///////////////                         DECOMPRESSOR                        /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	proj_decompressor decompressor(	.dcInstOut(dcInstOut), 
					.dcInstIn32bit(ifidInstOut));

/////////////////////////////////////////////////////////////////////////////////////////////
///////////////                         REGISTER FILE                       /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	assign rd = memwbInstOut[11:7];
	assign rs1 = dcInstOut[19:15];
	assign rs2 = dcInstOut[24:20];

	proj_regFile regFile(	.rfReadAddr1(rs1), 
				.rfReadAddr2(rs2),
				.rfWriteAddr(rd),
				.rfDataIn   (memwbFinalWb), 
				.rfDataOut1 (rfDataOut1),
				.rfDataOut2 (rfDataOut2),
				.rfWriteEn  (memwbRegWEn),
				.clk      (clk),
				.rst      (rst));

	// Double Pumping muxes
	logic [31:0] pumpMuxOut1, pumpMuxOut2;
	assign pumpMuxOut1 = (fuFwdMuxF ? memwbFinalWb : rfDataOut1);
	assign pumpMuxOut2 = (fuFwdMuxG ? memwbFinalWb : rfDataOut2);

//==========================//
// ID/EX Pipeline Register
//==========================//

	logic [159:0] muxOutIdexInstReg;
	logic [19:0] muxOutIdexCtrlReg;

	// mux to select either send inst in register, or stall or nop
	//Instruction and data mux
	proj_mux4x1 #(160) idexRegInstMux (	.muxOut(muxOutIdexInstReg), 
						.muxIn1({pumpMuxOut2, pumpMuxOut1, ifidPcPlus4, ifidPcOut, dcInstOut}), 
						.muxIn2({pumpMuxOut2, pumpMuxOut1, ifidPcPlus4, ifidPcOut, 32'h0000033}), 
						.muxIn3({pumpMuxOut2, pumpMuxOut1, ifidPcPlus4, ifidPcOut, 32'h0000033}), 
						.muxIn4({pumpMuxOut2, pumpMuxOut1, ifidPcPlus4, ifidPcOut, 32'h0000033}), 
						.muxSel({hdFlush,hdStall}));

	//constrol signals mux
	proj_mux4x1 #(20) idexRegCtrlMux (	.muxOut(muxOutIdexCtrlReg), 
						.muxIn1({dpStoreType, dpLoadType, dpWBSel, dpALUSel, dpRegWEn, dpMemRW, dpBSel, dpASel, dpBrUnsigned, dpPcSel, dpImmSel}), 
						.muxIn2(20'b0), 
						.muxIn3(20'b0), 
						.muxIn4(20'b0), 
						.muxSel({hdFlush,hdStall}));


	register_async_rst #(180) idexReg_2 (	.din({muxOutIdexCtrlReg, muxOutIdexInstReg}), 
						.clk(clk), 
						.rst_l(rst), 
						.dout({idexStoreType, idexLoadType, idexWBSel, idexALUSel, idexRegWEn, idexMemRW, idexBSel, idexASel, idexBrUnsigned, idexPcSel, idexImmSel, idexRfDataOut2, idexRfDataOut1, idexPcPlus4, idexPcOut, idexInstOut}));

/////////////////////////////////////////////////////////////////////////////////////////////
////////////                        FORWARDING UNIT                         /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	proj_forwardingUnit forwardingUnit(	.fuFwdMuxA(fuFwdMuxA), 
						.fuFwdMuxB(fuFwdMuxB),
						.fuFwdMuxC(fuFwdMuxC),
						.fuFwdMuxD(fuFwdMuxD), 
						.fuFwdMuxE(fuFwdMuxE),
						.fuFwdMuxF(fuFwdMuxF),
						.fuFwdMuxG(fuFwdMuxG),
						.fuAsel(idexASel), 
						.fuBsel(idexBSel),  
						.fuRegWEnMem(exmemRegWEn),
						.fuRegWEnWb(memwbRegWEn),
						.fuInstId(dcInstOut),
						.fuInstEx(idexInstOut), 
						.fuInstMem(exmemInstOut),
						.fuInstWb(memwbInstOut));

/////////////////////////////////////////////////////////////////////////////////////////////
////////////                     HAZARD DETECTION UNIT                      /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	// Send pcSel from main controller, send the branch pcSel only if branch instruction is encountered
	// Branch pcSel is generated from the new controller in execute stage
	// Jalr is also checked to send the 

	proj_hazardDetUnit hazardDetUnit(	.hdStall(hdStall), 
						.hdFlush(hdFlush), 
						.hdPcSel(((idexInstOut[6:0] == 7'b1101111 || idexInstOut[6:0] == 7'b1100111) ? idexPcSel : cujPcSel)), 
						.hdInstId(dcInstOut), 
						.hdInstEx(idexInstOut));

/////////////////////////////////////////////////////////////////////////////////////////////
///////////////////                           ALU                           /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////
	
	logic [31:0] muxOutAluSrcA, muxOutAluSrcB;

	proj_mux4x1 #(32) muxAluSrcA (	.muxOut(muxOutAluSrcA), 
					.muxIn1(exmemAluResult), 
					.muxIn2(memwbFinalWb), 
					.muxIn3(idexRfDataOut1), 
					.muxIn4(idexPcOut), 
					.muxSel(fuFwdMuxA));

	proj_mux4x1 #(32) muxAluSrcB (	.muxOut(muxOutAluSrcB), 
					.muxIn1(exmemAluResult), 
					.muxIn2(memwbFinalWb), 
					.muxIn3(idexRfDataOut2), 
					.muxIn4(igImmOut), 
					.muxSel(fuFwdMuxB));

	proj_ALU alu(	.aluResult(aluResult),
			.aluSelect(idexALUSel),
			.srcA(muxOutAluSrcA),
			.srcB(muxOutAluSrcB));

/////////////////////////////////////////////////////////////////////////////////////////////
////////////                        IMMEDIATE GENERATOR                     /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////


	proj_immGen immGen(	.igImmOut(igImmOut), 
				.igImmSel(idexImmSel), 
				.igInstruction(idexInstOut));


/////////////////////////////////////////////////////////////////////////////////////////////
///////////////////                    BRANCH CONTROLLER                    /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	proj_controlUnitJump cuBranch(	.cujPcSel(cujPcSel), 
					.cujBrEq(dpBrEq), 
					.cujBrLt(dpBrLt), 
					.cujInstEx(idexInstOut));

	//Connect with PC mux
	// sending either pcSel from main controller or branch controller to PC sel
	assign newPcSel = ((idexInstOut[6:0] == 7'b1100011) ? cujPcSel : idexPcSel);

/////////////////////////////////////////////////////////////////////////////////////////////
///////////////////                    BRANCH COMPARATOR                    /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	logic [31:0] muxOutBcIn1;
	logic [31:0] muxOutBcIn2;

	proj_mux4x1 #(32) muxOutBc1 (	.muxOut(muxOutBcIn1), 
					.muxIn1(exmemAluResult), 
					.muxIn2(memwbFinalWb), 
					.muxIn3(idexRfDataOut1), 
					.muxIn4(32'b0), 
					.muxSel(fuFwdMuxD));

	proj_mux4x1 #(32) muxOutBc2 (	.muxOut(muxOutBcIn2), 
					.muxIn1(exmemAluResult), 
					.muxIn2(memwbFinalWb), 
					.muxIn3(idexRfDataOut2), 
					.muxIn4(32'b0), 
					.muxSel(fuFwdMuxE));

	proj_branchComp branchcomp(	.bcBrEq(dpBrEq), 
					.bcBrLt(dpBrLt), 
					.bcBrUnsigned(idexBrUnsigned), 
					.bcInput1(muxOutBcIn1), 
					.bcInput2(muxOutBcIn2));

//============================//
// EX/MEM Pipeline Register
//============================//
	
	logic [31:0] muxOutMemDataIn;

	proj_mux4x1 #(32) muxMemDataIn(	.muxOut(muxOutMemDataIn), 
					.muxIn1(idexRfDataOut2), 
					.muxIn2(exmemAluResult), 
					.muxIn3(memwbFinalWb), 
					.muxIn4(32'b0), 
					.muxSel(fuFwdMuxC));

	register_async_rst #(169) exmemReg_3 (	.din({idexStoreType, idexLoadType, idexWBSel, idexRegWEn, idexMemRW, aluResult, muxOutMemDataIn, idexPcPlus4, idexPcOut, idexInstOut}), 
						.clk(clk), 
						.rst_l(rst), 
						.dout({exmemStoreType, exmemLoadType, exmemWBSel, exmemRegWEn, exmemMemRW, exmemAluResult, exmemRfDataOut2, exmemPcPlus4, exmemPcOut, exmemInstOut}));

/////////////////////////////////////////////////////////////////////////////////////////////
////////////                           DATA MEMORY                          /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	proj_dataMemory datamem(	.dmDataOut(dmDataOut), 
					.dmDataIn(exmemRfDataOut2), 
					.dmAddr(exmemAluResult), 
					.dmWriteEn(exmemMemRW),
					.dmLoadType(exmemLoadType),
					.dmStoreType(exmemStoreType), 
					.clk(clk),
					.rst(rst));	
	
/////////////////////////////////////////////////////////////////////////////////////////////
////////////                            WRITEBACK                           /////////////////
/////////////////////////////////////////////////////////////////////////////////////////////

	assign finalWb = (exmemWBSel == 2'b00) ? dmDataOut : (exmemWBSel == 2'b01) ? exmemAluResult :
	        	 (exmemWBSel == 2'b10) ? exmemPcPlus4 : 32'b0;

//===========================//
// MEM/WB Pipeline Register
//===========================//

	register_async_rst #(97) memwbReg_4 (	.din({exmemPcOut, exmemRegWEn, finalWb, exmemInstOut}), 
						.clk(clk), 
						.rst_l(rst), 
						.dout({memwbPcOut, memwbRegWEn, memwbFinalWb, memwbInstOut}));


endmodule