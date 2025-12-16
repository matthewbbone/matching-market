using CSV
using Downloads
using DataFrames
using StatsBase
using XLSX
using Distributions

include("structures.jl")

## TODO use either iwas or dwas for final analyis
task_rate_url = "https://www.onetcenter.org/dl_files/database/db_29_1_text/Task%20Ratings.txt"
task_dwa_url = "https://www.onetcenter.org/dl_files/database/db_29_1_text/Tasks%20to%20DWAs.txt"
dwa_iwa_url = "https://www.onetcenter.org/dl_files/database/db_29_1_text/DWA%20Reference.txt"
# iwa_url = "https://www.onetcenter.org/dl_files/database/db_29_1_text/IWA%20Reference.txt"
# task_df = CSV.read(Downloads.download(task_rate_url), DataFrame, delim = '\t', header = 1)
# CSV.write("../raw_data/task_df.csv", task_df)
# task_dwa_df = CSV.read(Downloads.download(task_dwa_url), DataFrame, delim = '\t', header = 1)
# CSV.write("../raw_data/task_dwa_df.csv", task_dwa_df)
# dwa_df = CSV.read(Downloads.download(dwa_iwa_url), DataFrame, delim = '\t', header = 1)
# CSV.write("../raw_data/dwa_df.csv", dwa_df)

task_df = CSV.read("../raw_data/task_df.csv", DataFrame)
task_dwa_df = CSV.read("../raw_data/task_dwa_df.csv", DataFrame)
dwa_df = CSV.read("../raw_data/dwa_df.csv", DataFrame)

# gwa_url = "https://www.onetcenter.org/dl_files/database/db_29_1_text/Work%20Activities.txt"
# gwa_df = CSV.read(Downloads.download(gwa_url), DataFrame, delim = '\t', header = 1)
## TODO use relevence or some more intelligent combination of importance and relevance

# may 2023 OEWS occupational data accessed 12/5/24
# https://www.bls.gov/oes/current/oes_nat.htm
oews_df = DataFrame(XLSX.readtable("../raw_data/oes_research_2023_allsectors.xlsx", "stateindustry"))

function fit_loss(mu, sigma, quantiles, alphas)
    dist = LogNormal(mu, sigma)
    quantiles_fit = quantile.(dist, alphas)
    loss = sum((quantiles_fit .- quantiles).^2)
    return loss
end

function lognorm_fit(quantiles, mean, alphas = [.1, .25, .5, .75, .9])

    norm_quantiles = -2 * quantile.(Normal(0, 1), alphas)
    data_quantiles = [2*(log(x) - log(mean)) for x in quantiles]

    # quadratic formula
    sigma_pos = (-norm_quantiles + sqrt.(complex(norm_quantiles.^2 - 4*data_quantiles))) / 2
    sigma_neg = (-norm_quantiles - sqrt.(complex(norm_quantiles.^2 - 4*data_quantiles))) / 2
    sigmas = vcat(sigma_pos, sigma_neg)

    # filter out imaginary solutions
    sigmas = filter(x -> imag(x) == 0, sigmas) 
    sigmas = real(sigmas)

    mus = log(mean) .- sigmas.^2 ./ 2

    losses::Vector{Float64} = []
    for i in 1:length(mus)
        if mus[i] < 0 || sigmas[i] < 0
            push!(losses, Inf)
            continue
        end
        push!(losses, fit_loss(mus[i], sigmas[i], quantiles, alphas))
    end

    sorted_idx = sortperm(losses)
    ordered_mus = mus[sorted_idx]
    ordered_sigmas = sigmas[sorted_idx]

    # take top half of sorted mus and sigmas
    top_mus = ordered_mus[1:floor(Int, length(ordered_mus)/2)]
    top_sigmas = ordered_sigmas[1:floor(Int, length(ordered_sigmas)/2)]

    min_mus = minimum(top_mus)
    max_mus = maximum(top_mus)

    min_sigmas = minimum(top_sigmas)
    max_sigmas = maximum(top_sigmas)

    # grid search within top parameter ranges
    mu_range = range(min_mus, max_mus, length=10)
    sigma_range = range(min_sigmas, max_sigmas, length=10)
    best_loss = Inf
    best_mu = 0 
    best_sigma = 0
    for mu in mu_range
        for sigma in sigma_range
            loss = fit_loss(mu, sigma, quantiles, alphas)
            if loss < best_loss
                best_loss = loss
                best_mu = mu
                best_sigma = sigma
            end
        end
    end

    return best_mu, best_sigma
end

function softmax(x, t)
    exps = exp.(Iterators.flatten(x) ./ t)
    return exps ./ sum(exps)
end

function generate_tasklist(n_tasks, df)
    df = copy(df)
    n_tasks = min(nrow(df), n_tasks)
    tasks = sample(df[!, :task], Weights(df[!, :prob]), n_tasks, replace = false)
    return Set(tasks)
end

function generate_population(pop_size, n_tasks, occ_task_dist_df, employment_dist_df)

    occ_groups_df = groupby(occ_task_dist_df, :occ)

    job_sample = sample(
        1:nrow(employment_dist_df), 
        Weights(employment_dist_df[!, :"PROP_EMP"]), 
        pop_size, 
        replace = true
    )
    worker_sample = sample(
        1:nrow(employment_dist_df), 
        Weights(employment_dist_df[!, :"PROP_EMP"]), 
        pop_size, 
        replace = true
    )

    jobs::Vector{Job} = []
    for i in 1:pop_size
        wage = rand(employment_dist_df[job_sample[i], :wage_dist])
        min_wage = wage * .9
        max_wage = wage * 1.1
        push!(jobs,
            Job(
                id=i, 
                occupation=employment_dist_df[job_sample[i],:"OCC_TITLE"], 
                location=employment_dist_df[job_sample[i],:"AREA_TITLE"],
                industry=employment_dist_df[job_sample[i],:"NAICS_TITLE"],
                ## TODO: sample wage from distribution
                minwage = round(min_wage),
                maxwage = round(max_wage),
                tasks=generate_tasklist(n_tasks, occ_groups_df[(employment_dist_df[job_sample[i],:"OCC_CODE"],)])
            )
        )
    end

    workers::Vector{Worker} = []
    for i in 1:pop_size
        wage = rand(employment_dist_df[job_sample[i], :wage_dist])
        push!(workers,
            Worker(
                id=i, 
                occupation=employment_dist_df[worker_sample[i], :"OCC_TITLE"], 
                location=employment_dist_df[worker_sample[i], :"AREA_TITLE"],
                industry=employment_dist_df[worker_sample[i], :"NAICS_TITLE"],
                ## TODO: Reservation wage is 90% of randomly sampled wage
                reswage=round(rand(employment_dist_df[job_sample[i], :wage_dist]) * .8),
                tasks=generate_tasklist(n_tasks, occ_groups_df[(employment_dist_df[worker_sample[i],:"OCC_CODE"],)])
            )
        )
    end

    return jobs, workers
end

function generate_gwa_probs(gwa_df)

    gwa_df = filter(:"Scale ID" => n -> n == "IM", gwa_df)
    gwa_df = filter(:"Recommend Suppress" => n -> n == "N", gwa_df)
    gwa_df = select(gwa_df, :"O*NET-SOC Code", :"Element ID", :"Element Name", :"Data Value")

    gwa_df[!, :"O*NET-SOC Code"] = map(x -> split(x, ".")[1], gwa_df[!, :"O*NET-SOC Code"])
    gwa_probs_df = gwa_df |> 
        x -> groupby(x, [:"O*NET-SOC Code", :"Element Name"]) |> 
        x -> combine(x, :"Data Value" => mean => :"Data Value")
    gwa_probs_df2 = gwa_probs_df |>
        x -> groupby(x, :"O*NET-SOC Code") |>
        x -> combine(x, :"Data Value" => (x -> softmax(x, 1)) => :prob)
    gwa_probs_df[!, :prob] = gwa_probs_df2[!, :prob]

    rename!(gwa_probs_df, Dict(
        [:"O*NET-SOC Code", :"Element Name", :"Data Value", :"prob"] .=> 
        [:occ, :task, :value, :prob]
    ))
    
    return gwa_probs_df

end

function generate_dwa_probs(task_df, task_dwa_df, dwa_df)

    task_df = filter(:"Scale ID" => n -> n == "RT", task_df)
    task_df = filter(:"Recommend Suppress" => n -> n == "N", task_df)

    dwa_probs_df = task_df[!, [:"O*NET-SOC Code", :"Task ID", :"Data Value"]] |>
        x -> innerjoin(x, 
                task_dwa_df[!,[:"O*NET-SOC Code", :"Task ID", :"DWA ID"]], 
                on = [:"O*NET-SOC Code", :"Task ID"]
            ) |>
        x -> innerjoin(x, dwa_df[!,[:"DWA ID", "DWA Title"]], on = :"DWA ID")
    
    dwa_probs_df[!, :"O*NET-SOC Code"] = map(x -> split(x, ".")[1], dwa_probs_df[!, :"O*NET-SOC Code"])
    dwa_probs_df = dwa_probs_df |>
        x -> groupby(x, [:"O*NET-SOC Code", :"DWA Title"]) |> 
        x -> combine(x, :"Data Value" => mean => :"Data Value")
    
    dwa_probs_df2 = dwa_probs_df |>
        x -> groupby(x, :"O*NET-SOC Code") |>
        x -> combine(x, :"Data Value" => (x -> softmax(x, 1)) => :prob)
    dwa_probs_df[!, :prob] = dwa_probs_df2[!, :prob]

    rename!(dwa_probs_df, Dict(
        [:"O*NET-SOC Code", :"DWA Title", :"Data Value", :"prob"] .=> 
        [:occ, :task, :value, :prob]
    ))

end

function determine_preferences(workers, jobs, oews_df)

    states = unique(oews_df[!, :"AREA_TITLE"])

    # add second part for moving out of state
    for state in states

        state_workers = filter(w -> w.location == state, workers)
        state_jobs = filter(j -> j.location == state, jobs)

        for w in state_workers
            for j in state_jobs
                if j.minwage >= w.reswage &&
                    length(w.tasks ∩ j.tasks) / length(j.tasks) >= .25
                    push!(w.preferences, j.id)
                    push!(j.preferences, w.id)
                end
            end
        end
    end

    # sort wokrer preferences by wage
    for w in workers
        w.preferences = sort(w.preferences, by = x -> jobs[x].maxwage, rev=true)
        w.applications = copy(w.preferences)
    end

    # sort job preferences by task fit
    for j in jobs
        j.preferences = sort(j.preferences, by = x -> length(intersect(workers[x].tasks, j.tasks)), rev=true)
    end
end

function generate_workforce_probs(oews_df)
    oews_df2 = oews_df |>
        x -> filter(row ->
            row[:"I_GROUP"] == "sector" &&
            row[:"O_GROUP"] == "detailed" &&
            row[:"OCC_CODE"] in wa_probs_df[!, :occ] &&
            ## TODO: remove these lines and intelligently impute missing values
            row[:"TOT_EMP"] isa Number &&
            row[:"A_PCT10"] isa Number &&
            row[:"A_PCT25"] isa Number &&
            row[:"A_MEDIAN"] isa Number &&
            row[:"A_PCT75"] isa Number &&
            row[:"A_PCT90"] isa Number,
            x
        ) |>
        x -> select(x, 
            :"OCC_CODE", 
            :"OCC_TITLE", 
            :"AREA_TITLE",
            :"NAICS",
            :"NAICS_TITLE",
            :"TOT_EMP", 
            :"A_MEAN", 
            :"A_PCT10", 
            :"A_PCT25", 
            :"A_MEDIAN", 
            :"A_PCT75", 
            :"A_PCT90"
        )

    wage_dists = []
    for row in eachrow(oews_df2)
        mu, sigma = lognorm_fit(
            [row[:"A_PCT10"], row[:"A_PCT25"], row[:"A_MEDIAN"], row[:"A_PCT75"], row[:"A_PCT90"]],
            row[:"A_MEAN"]
        )
        push!(wage_dists, LogNormal(mu, sigma))
    end

    oews_df2[!, :wage_dist] = wage_dists
    oews_df2[!, :"PROP_EMP"] = oews_df2."TOT_EMP" ./ sum(oews_df2."TOT_EMP")

    return oews_df2

end

# creating working activity probabilities by occupation
wa_probs_df = generate_dwa_probs(task_df, task_dwa_df, dwa_df)
oews_df2 = generate_workforce_probs(oews_df)

# getting the occupational employment statistics

jobs, workers = generate_population(10_000, 10, wa_probs_df, oews_df2)
determine_preferences(workers, jobs, oews_df2)





