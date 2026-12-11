#!/bin/bash
#SBATCH --mem=20gb # Job memory request
#SBATCH -c 1 # max nr threads
#SBATCH --time=5:00:00           # Time limit hrs:min:sec
#SBATCH --output=R-%x.%j.out   # Standard output and error log
#SBATCH --error=R-%x.%j.err
#SBATCH --partition=highmem

# VARIABLES TO CHANGE #############################################################
sample_name=PATIENT # <<<<<<<<<<<---------------- SAMPLE NAME (ALWAYS CHANGE)     #
scriptPath=/mnt/bioinfnas/immuno/plevy/proj/hmftools/oncoanalyser-wrapper         #
###################################################################################

# VARIABLES TO CHECK (Change only if required) #####################################################################################################
rna_analysis=yes # <<<<<<<<<<<---------------- CHANGE TO "no" if DNA only analysis
flanks_size=15 # <<<<<<<<<<<---------------- flank+MUT+flank (15 generates 31mers, 12 generates 25mers...)
data=/mnt/bioinfnas/immuno/plevy/proj/hmftools/${sample_name}/output/${sample_name} # <<<<<<<<<<<---------------- PATH OF ONCOANALYSER OUTPUTS
ref_genome_version=38 # <<<<<<<<<<<---------------- 37 or 38
output_dir=neo_31 # will be created automatically
sample_id=${sample_name}T # <<<<<<< Double check, same as in input.csv
rna_sample_id=${sample_id}_RNA # <<<<<<< Double check that one, sometimes {sample_id}RNA (without "_")
####################################################################################################################################################

# VARIABLES TO KEEP (Only change if you know what you're doing!) ###################################################################################
purple_sv_vcf=/data/purple/${sample_id}.purple.sv.vcf.gz
purple_somatic_vcf=/data/purple/${sample_id}.purple.somatic.vcf.gz
sample_rna_bam=/data/alignments/${rna_sample_id}/${rna_sample_id}.md.bam # oncoanalyser 3.0 layout
sage_rna_vcf=/data/sage_append/${sample_id}/${sample_id}.sage.append.vcf.gz # oncoanalyser 3.0 layout

cancer_type=Skin

if [[ "$ref_genome_version" == "37" ]]; then
	ref_genome=/ref/ref_genome/37/Homo_sapiens.GRCh37.GATK.illumina.fasta
	ensembl_dir=/ref/reference_data/3.0.0/hmf_pipeline_resources.37_v3.0.0--8/common/ensembl_data
	known_fusion_file=/ref/reference_data/3.0.0/hmf_pipeline_resources.37_v3.0.0--8/dna/sv/known_fusion_data.37.csv
	cohort_tpm_medians=/ref/neo/hmf_tpm_medians.37.csv
elif [[ "$ref_genome_version" == "38" ]]; then
	ref_genome=/ref/ref_genome/v2.0.0/38/GRCh38_masked_exclusions_alts_hlas.fasta # same genome oncoanalyser aligns to (GRCh38_hmf in hmf.local.config)
	ensembl_dir=/ref/reference_data/3.0.0/hmf_pipeline_resources.38_v3.0.0--8/common/ensembl_data
	known_fusion_file=/ref/reference_data/3.0.0/hmf_pipeline_resources.38_v3.0.0--8/dna/sv/known_fusion_data.38.csv
	cohort_tpm_medians=/ref/neo/hmf_tpm_medians.38.csv
else
    echo "Unsupported ref_genome_version: $ref_genome_version"
    exit 1
fi

purple_dir=/data/purple
isofox_dir=/data/${output_dir}/isofox_prepared # staged copy of oncoanalyser's isofox dir (see below)
lilac_dir=/data/lilac
binding_dir=/ref/neo/binding
###########################################################################################################################################

# Create Neo output dir
mkdir -p ${data}/${output_dir}

# LINX (for SV-fusion-derived neoepitopes)
docker run --rm \
    -v ${PWD}:/work \
    -w /work \
    -v ${data}:/data \
    -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools:/tools \
    -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools_ref:/ref \
    eclipse-temurin:17-jre-jammy \
    java -jar /tools/linx_v2.2.jar \
    -sample ${sample_id} \
    -sv_vcf ${purple_sv_vcf} \
    -purple_dir ${purple_dir} \
    -ref_genome_version ${ref_genome_version} \
    -ensembl_data_dir ${ensembl_dir} \
    -known_fusion_file ${known_fusion_file} \
    -write_neo_epitopes \
    -no_vis_files \
    -output_dir /data/${output_dir}

# Run Neo to find neoepitopes
docker run --rm \
    -v ${PWD}:/work \
    -w /work \
    -v ${data}:/data \
    -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools:/tools \
    -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools_ref:/ref \
    eclipse-temurin:17-jre-jammy \
    java \
    -Xmx16G \
    -jar /tools/neo_v1.3-beta.1.jar \
    \
    -sample ${sample_id} \
    -somatic_vcf ${purple_somatic_vcf} \
    -ref_genome ${ref_genome} \
    -ref_genome_version ${ref_genome_version} \
    -ensembl_data_dir ${ensembl_dir} \
    -output_dir /data/${output_dir} \
    -log_debug \
    -req_amino_acids ${flanks_size} \
    -linx_dir /data/${output_dir}

# Run Isofox to annotate fusions with RNA (optional)
if [ -n "$rna_analysis" ] && [ "$rna_analysis" = "yes" ]; then
    # oncoanalyser 3.0 names Isofox outputs after the tumour DNA sample (${sample_id}.isf.*), but NeoScorer
    # looks for <rna_sample>.isf.transcript_data.tsv. Stage relative symlinks under both names (they resolve
    # inside the container too) so oncoanalyser's own isofox/ folder is left untouched.
    prep=${data}/${output_dir}/isofox_prepared
    mkdir -p ${prep}
    for f in ${data}/isofox/${sample_id}.isf.*; do
        b=$(basename ${f})
        [[ "${b}" == *.isf.neoepitope.tsv ]] && continue # regenerated below into ${prep}
        ln -sfn ../../isofox/${b} ${prep}/${b}
        ln -sfn ../../isofox/${b} ${prep}/${rna_sample_id}${b#${sample_id}}
    done

    docker run --rm \
        -v ${PWD}:/work \
        -w /work \
        -v ${data}:/data \
        -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools:/tools \
        -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools_ref:/ref \
        eclipse-temurin:17-jre-jammy \
        java \
        -Xmx16G \
        -jar /tools/isofox_v1.7.1.jar \
        -sample ${sample_id} \
        -functions NEO_EPITOPES \
        -neo_dir /data/${output_dir} \
        -bam_file ${sample_rna_bam} \
        -ref_genome ${ref_genome} \
        -ref_genome_version ${ref_genome_version} \
        -ensembl_data_dir ${ensembl_dir} \
        -output_dir ${isofox_dir} \
        -log_debug
    ln -sfn ${sample_id}.isf.neoepitope.tsv ${prep}/${rna_sample_id}.isf.neoepitope.tsv
fi

# Finally Neo-Scorer

if [ -n "$rna_analysis" ] && [ "$rna_analysis" = "yes" ]; then
    docker run --rm \
        -v ${PWD}:/work \
        -w /work \
        -v ${data}:/data \
        -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools:/tools \
        -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools_ref:/ref \
        eclipse-temurin:17-jre-jammy \
        java \
        -Xmx16G \
        -cp /tools/neo_v1.3-beta.1.jar com.hartwig.hmftools.neo.score.NeoScorer\
        -sample ${sample_id} \
        -rna_sample ${rna_sample_id} \
        -cancer_type ${cancer_type} \
        -neo_dir /data/${output_dir} \
        -isofox_dir ${isofox_dir} \
        -lilac_dir ${lilac_dir} \
        -purple_dir ${purple_dir} \
        -rna_somatic_vcf ${sage_rna_vcf} \
        -ensembl_data_dir ${ensembl_dir} \
        -score_file_dir ${binding_dir} \
        -cancer_tpm_medians_file ${cohort_tpm_medians} \
        -rank_threshold 0 \
        -write_types "ALLELE_PEPTIDE;NEOEPITOPE" \
        -output_dir /data/${output_dir} \
        -log_debug
else
    docker run --rm \
        -v ${PWD}:/work \
        -w /work \
        -v ${data}:/data \
        -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools:/tools \
        -v /mnt/bioinfnas/immuno/Jonatan/References/hmftools_ref:/ref \
        eclipse-temurin:17-jre-jammy \
        java \
        -Xmx16G \
        -cp /tools/neo_v1.3-beta.1.jar com.hartwig.hmftools.neo.score.NeoScorer\
        -sample ${sample_id} \
        -cancer_type ${cancer_type} \
        -neo_dir /data/${output_dir} \
        -lilac_dir ${lilac_dir} \
        -purple_dir ${purple_dir} \
        -ensembl_data_dir ${ensembl_dir} \
        -score_file_dir ${binding_dir} \
        -cancer_tpm_medians_file ${cohort_tpm_medians} \
        -rank_threshold 0 \
        -write_types "ALLELE_PEPTIDE;NEOEPITOPE" \
        -output_dir /data/${output_dir} \
        -log_debug
fi

# Add ProximalVariant column to the neoepitope file (indicates if there is another variant potentially in the same epitope)
python3 ${scriptPath}/add_neighbor.py ${data}/${output_dir}/${sample_id}.neo.neoepitope.tsv ${data}/${output_dir}/${sample_id}.neo.neoepitope.final.tsv ${flanks_size}

# Add HGVSg annotation to the neoepitope file
python3 ${scriptPath}/add_hgvs.py ${data}/${output_dir}/${sample_id}.neo.neoepitope.final.tsv ${data}/pave/somatic/${sample_id}.pave.somatic.vcf.gz ${data}/${output_dir}/${sample_id}.neo.neoepitope.final_hgvs.tsv