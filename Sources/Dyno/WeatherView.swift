import DynoCore
import SwiftUI

struct WeatherView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    private let text = WeatherText()
    @State private var search = ""
    @State private var results: [WeatherLocation] = []
    @State private var searchError: String?
    @State private var searching = false
    @State private var managingLocations = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if store.state.locations.count == 1 { Text(store.state.locations[0].name).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1).accessibilityAddTraits(.isHeader) } else { places }
                Spacer(minLength: 0)
                Button(store.state.preferences.fahrenheit ? "°F" : "°C") {
                    store.state.preferences.fahrenheit.toggle(); store.changed()
                }.buttonStyle(DynoButtonStyle()).help("Switch temperature units")
                IconButton(symbol: "plus", label: "Manage locations") { managingLocations.toggle() }
                IconButton(symbol: "arrow.clockwise", label: "Refresh weather") { Task { await store.refreshWeather() } }
                    .disabled(store.loadingWeather)
            }
            if managingLocations || store.state.locations.isEmpty { locationSearch }
            if let cache = store.currentWeather {
                hero(cache.forecast)
                hourly(cache.forecast)
                daily(cache.forecast)
                Text("Updated \((cache.forecast.updatedAt ?? cache.fetchedAt).formatted(date: .omitted, time: .shortened)) · Times of \(cache.forecast.timezone) · Daily ranges come from the hourly forecast.")
                    .font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).fixedSize(horizontal: false, vertical: true)
                if let attribution = cache.forecast.attribution { WeatherAttributionView(attribution: attribution) }
            } else if store.loadingWeather { ProgressView("Fetching your forecast…").frame(maxWidth: .infinity).padding(30) }
            if let error = store.weatherError { Text(error + (store.currentWeather != nil ? " Showing the last saved forecast." : "")).font(.system(size: 13)).foregroundStyle(DynoPalette.ink) }
        }
        .onDisappear { searchTask?.cancel(); searching = false }
    }
    private var places: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(store.state.locations) { location in
                    let selected = store.selectedLocation?.id == location.id
                    Button { store.selectLocation(location.id) } label: {
                        Text(location.name).font(.system(size: 13, weight: selected ? .medium : .regular))
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(selected ? DynoPalette.elevated : DynoPalette.surface, in: Capsule())
                            .foregroundStyle(selected ? DynoPalette.ink : DynoPalette.secondary)
                    }.buttonStyle(DynoPlainButtonStyle(radius: 14, outset: 2)).accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }.padding(3)
        }.scrollIndicators(.hidden).padding(-3)
    }
    private var locationSearch: some View {
        DynoCard("Your places") {
            HStack {
                DynoTextField("Search city or postal code", text: $search).onSubmit { findLocations() }
                Button("Search") { findLocations() }.buttonStyle(DynoButtonStyle()).disabled(search.trimmingCharacters(in: .whitespaces).count < 2 || searching)
                if searching { ProgressView().controlSize(.small) }
            }
            Text("Place searches use Apple Maps; selected coordinates are sent directly to MET Norway. No account, API key or GPS permission is needed.")
                .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
            if let searchError { Text(searchError).foregroundStyle(DynoPalette.ink) }
            ForEach(results) { location in
                Button {
                    store.addLocation(location)
                    results = []
                    search = ""
                    managingLocations = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(location.name)
                            Text(location.subtitle).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill").foregroundStyle(accent.color)
                    }
                }.buttonStyle(DynoPlainButtonStyle())
            }
            if managingLocations {
                ForEach(store.state.locations) { location in
                    HStack {
                        Text(location.name)
                        Spacer()
                        Button("Remove") { store.removeLocation(location.id) }.buttonStyle(DynoButtonStyle())
                    }
                }
            }
        }
    }
    private func findLocations() {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return }
        searchTask?.cancel()
        searching = true
        searchError = nil
        searchTask = Task {
            defer { searching = false }
            do {
                let locations = try await WeatherService.search(query)
                guard !Task.isCancelled else { return }
                results = locations
                if locations.isEmpty { searchError = "No matching locations. Try a nearby city." }
            } catch {
                guard !Task.isCancelled else { return }
                searchError = error.localizedDescription
            }
        }
    }
    private func hero(_ forecast: WeatherForecast) -> some View {
        DynoCard {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.temperature(forecast.current.temperature_2m)).font(.system(size: 55, weight: .ultraLight, design: .rounded)).tracking(-2)
                    if let apparent = forecast.current.apparent_temperature {
                        Text("\(forecast.current.summary ?? forecast.condition.label) · Feels like \(store.temperature(apparent))").foregroundStyle(DynoPalette.secondary)
                    } else { Text(forecast.current.summary ?? forecast.condition.label).foregroundStyle(DynoPalette.secondary) }
                    HStack(spacing: 14) {
                        Label(text.wind(kilometresPerHour: forecast.current.wind_speed_10m), systemImage: "wind")
                        Label("\(Int(forecast.current.relative_humidity_2m))%", systemImage: "humidity")
                    }.font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                }
                Spacer()
                WeatherAnimation(condition: forecast.condition, isDay: forecast.current.is_day == 1, enabled: store.expanded && store.tab == .weather && store.state.preferences.animateWeather && !store.state.preferences.reduceMotion)
                    .frame(width: 175, height: 155)
            }.padding(.horizontal, 6)
        }
    }
    private func hourly(_ forecast: WeatherForecast) -> some View {
        let hours = forecast.hourly
        let start = hours.epoch?.lastIndex(where: { $0 <= store.now.timeIntervalSince1970 }) ?? hours.time.firstIndex { $0.prefix(13) >= forecast.current.time.prefix(13) } ?? 0
        let indices = Array(hours.time.indices.dropFirst(start).prefix(8))
        return DynoCard("Next hours") {
            HStack {
                ForEach(indices, id: \.self) { index in
                    if index < hours.temperature_2m.count, index < hours.weather_code.count {
                        VStack(spacing: 9) {
                            let isDay = hours.daylight.flatMap { index < $0.count ? $0[index] : nil } ?? hourIsDay(hours.time[index])
                            Text(index == start ? "Now" : text.hour(hours.time[index])).foregroundStyle(DynoPalette.secondary)
                            Image(systemName: WeatherCondition(code: hours.weather_code[index]).symbol(isDay: isDay))
                                .symbolRenderingMode(.monochrome).font(.system(size: 18)).frame(height: 22)
                            Text(store.temperature(hours.temperature_2m[index])).fontWeight(.medium)
                            if let chance = hours.precipitation_probability, index < chance.count {
                                Text("\(Int(chance[index]))%").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
                            } else if let amounts = hours.precipitation_amount, index < amounts.count, let amount = amounts[index] {
                                let period = hours.precipitation_period_hours.flatMap { index < $0.count ? $0[index] : nil } ?? 1
                                Text("\(amount == 0 ? "–" : text.rain(millimetres: amount))\(amount > 0 && period > 1 ? "/\(period)h" : "")").font(.system(size: 10)).foregroundStyle(DynoPalette.secondary)
                            } else { Text("—").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary) }
                        }.frame(maxWidth: .infinity).font(.system(size: 12))
                    }
                }
            }
        }
    }
    private func hourIsDay(_ timestamp: String) -> Bool {
        let hour = Int(timestamp.suffix(5).prefix(2)) ?? 12
        return (6..<19).contains(hour)
    }
    private func daily(_ forecast: WeatherForecast) -> some View {
        DynoCard("Five-day outlook") {
            ForEach(Array(forecast.daily.time.enumerated()), id: \.offset) { index, day in
                if index < forecast.daily.weather_code.count, index < forecast.daily.temperature_2m_max.count, index < forecast.daily.temperature_2m_min.count {
                    HStack {
                        Text(index == 0 ? "Today" : text.weekday(day)).frame(width: 65, alignment: .leading)
                        Image(systemName: WeatherCondition(code: forecast.daily.weather_code[index]).symbol(isDay: true)).symbolRenderingMode(.monochrome).frame(width: 30)
                        Text(WeatherCondition(code: forecast.daily.weather_code[index]).label).foregroundStyle(DynoPalette.secondary)
                        Spacer()
                        Text(store.temperature(forecast.daily.temperature_2m_min[index])).foregroundStyle(DynoPalette.secondary)
                        Text("—").foregroundStyle(DynoPalette.secondary)
                        Text(store.temperature(forecast.daily.temperature_2m_max[index])).frame(width: 35, alignment: .trailing)
                    }.font(.system(size: 13))
                }
            }
        }
    }
}

struct WeatherAnimation: View {
    @Environment(\.dynoAccent) private var accent
    var condition: WeatherCondition
    var isDay: Bool
    var enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !enabled || reduceMotion)) { timeline in
            let time = enabled && !reduceMotion ? timeline.date.timeIntervalSinceReferenceDate : 0
            Canvas { context, size in draw(in: context, size: size, time: time) }
        }
        .accessibilityLabel("\(isDay ? "Day" : "Night"), \(condition.label)")
    }
    private func draw(in context: GraphicsContext, size: CGSize, time: Double) {
        let center = CGPoint(x: size.width * 0.55, y: size.height * 0.4)
        if condition == .clear || condition == .cloudy {
            let glow = Path(ellipseIn: CGRect(x: center.x - 46, y: center.y - 46, width: 92, height: 92))
            context.fill(glow, with: .radialGradient(.init(colors: [accent.color.opacity(0.1), .clear]), center: center, startRadius: 12, endRadius: 46))
            let radius = 21 + sin(time * 0.8) * 1.5
            context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(accent.color.opacity(0.8)))
            if !isDay {
                var cutout = context
                cutout.blendMode = .destinationOut
                cutout.fill(Path(ellipseIn: CGRect(x: center.x - 9, y: center.y - 28, width: 38, height: 38)), with: .color(.black))
            } else {
                for index in 0..<10 {
                    let angle = Double(index) * .pi / 5 + time * 0.08
                    var ray = Path()
                    ray.move(to: CGPoint(x: center.x + cos(angle) * 29, y: center.y + sin(angle) * 29))
                    ray.addLine(to: CGPoint(x: center.x + cos(angle) * 35, y: center.y + sin(angle) * 35))
                    context.stroke(ray, with: .color(accent.color.opacity(0.5)), style: .init(lineWidth: 2, lineCap: .round))
                }
            }
        }
        if condition != .clear {
            let drift = sin(time * 0.5) * 5
            var cloud = Path()
            cloud.addEllipse(in: CGRect(x: 33 + drift, y: 65, width: 106, height: 30))
            cloud.addEllipse(in: CGRect(x: 46 + drift, y: 48, width: 45, height: 44))
            cloud.addEllipse(in: CGRect(x: 76 + drift, y: 39, width: 51, height: 50))
            context.fill(cloud, with: .linearGradient(.init(colors: [DynoPalette.ink.opacity(0.55), DynoPalette.ink.opacity(0.25)]), startPoint: CGPoint(x: 80, y: 40), endPoint: CGPoint(x: 80, y: 100)))
        }
        if [.rain, .storm, .snow].contains(condition) {
            var precipitation = Path()
            let speed = condition == .snow ? 16.0 : 65.0
            for index in 0..<24 {
                let seed = Double(index)
                let fall = (time * speed + seed * 21).truncatingRemainder(dividingBy: 67)
                let sway: Double = condition == .snow ? sin(time + seed) * 7 : -fall * 0.15
                let horizontal: Double = 35 + (seed * 29).truncatingRemainder(dividingBy: 105) + sway
                let point = CGPoint(x: horizontal, y: 89 + fall)
                if condition == .snow {
                    precipitation.addEllipse(in: CGRect(x: point.x, y: point.y, width: 2.5, height: 2.5))
                } else {
                    precipitation.move(to: point)
                    precipitation.addLine(to: CGPoint(x: point.x - 2, y: point.y + 8))
                }
            }
            if condition == .snow {
                context.fill(precipitation, with: .color(DynoPalette.ink.opacity(0.6)))
            } else {
                context.stroke(precipitation, with: .color(DynoPalette.ink.opacity(0.45)), style: .init(lineWidth: 1.3, lineCap: .round))
            }
        }
        if condition == .storm {
            var bolt = Path()
            bolt.move(to: CGPoint(x: 96, y: 86)); bolt.addLine(to: CGPoint(x: 81, y: 113))
            bolt.addLine(to: CGPoint(x: 94, y: 110)); bolt.addLine(to: CGPoint(x: 85, y: 134))
            bolt.addLine(to: CGPoint(x: 111, y: 101)); bolt.addLine(to: CGPoint(x: 98, y: 103)); bolt.closeSubpath()
            context.fill(bolt, with: .color(accent.color.opacity(0.65 + 0.25 * sin(time * 1.5))))
        }
        if condition == .fog {
            for index in 0..<4 {
                let drift = sin(time * 0.4 + Double(index)) * 8
                let rect = CGRect(x: 25 + drift, y: 99 + Double(index) * 10, width: Double(110 - index * 12), height: 3)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(DynoPalette.ink.opacity(0.3)))
            }
        }
    }
}

struct WeatherAttributionView: View {
    let attribution: WeatherProviderAttribution
    var body: some View {
        HStack {
            Link("Data from \(attribution.serviceName)", destination: attribution.legalPageURL).buttonStyle(DynoLinkStyle())
            Spacer()
            if let license = attribution.licenseURL { Link("CC BY 4.0", destination: license).buttonStyle(DynoLinkStyle()) }
        }.font(.system(size: 11))
    }
}
