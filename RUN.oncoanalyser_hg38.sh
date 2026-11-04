#!/bin/bash

# DO NOT CHANGE THESE LINES
INPUT=${1}
OUTPUT=${2}
OPT_ARGS=${3:-""} # optional arguments to pass to nextflow

# Create cache and tmp directories if they don't exist
mkdir -p cache
mkdir -p tmp

# Nextflow Run OA 3.0.0
nextflow run nf-core/oncoanalyser \
  -profile singularity \
  -revision 3.0.0 \
  --mode wgts \
  --genome GRCh38_hmf \
  --ref_data_hmf_data_path /mnt/bioinfnas/immuno/Jonatan/References/hmftools_ref/reference_data/3.0.0/hmf_pipeline_resources.38_v3.0.0--8 \
  --input ${INPUT} \
  --outdir ${OUTPUT} \
  -c /mnt/bioinfnas/immuno/plevy/proj/hmftools/oncoanalyser-wrapper/hmf.local.config \
  -resume \
  ${OPT_ARGS} 

  ## INFOS #################################################################################################################################################################################################################################################################
  # Make sure the following command was previously ran to consider Ensembl NMD-labeled transcripts as protein coding
  # sed -i 's/nonsense_mediated_decay/protein_coding/g' ensembl_trans_exon_data.csv in the ${ref_data_hmf_data_path}/common/ensembl_data folder
  # 
  # Make sure the ${ref_data_hmf_data_path}/dna/variants/gnomad folder contains all the files but empty to skip the PONGnomad filtering in Pave variant annotation
  # mv gnomad gnomad_bak && mkdir gnomad && ls gnomad_bak | xargs -I{} touch gnomad/{}
  ###########################################################################################################################################################################################################################################################################

  # Useful Options
  # --processes_manual \
  # --processes_include alignment,redux,cobalt,amber,sage