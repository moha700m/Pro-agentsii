import SwiftUI

struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    @State private var appeared = false

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack {
                        Spacer()
                        Menu {
                            ForEach(Lang.allCases) { l in
                                Button(l.title) { store.setLanguage(l) }
                            }
                        } label: {
                            Label(store.settings.language.title, systemImage: "globe")
                                .font(.plex(14, .medium))
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    BrandMark(size: 84)
                        .padding(.top, 24)
                        .scaleEffect(appeared ? 1 : 0.9)
                        .opacity(appeared ? 1 : 0)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("agentsii")
                            .font(.plex(40, .bold, relativeTo: .largeTitle))
                            .environment(\.layoutDirection, .leftToRight)
                        Text(tr("فريقك الذكي في جيبك. وكلاء وأدوات ومهارات و MCP، وكلها بمفاتيحك أنت.",
                                "Your AI team in your pocket. Agents, tools, skills and MCP, all on your own keys."))
                            .font(.plex(19, .medium, relativeTo: .title3))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(spacing: 12) {
                        feature("person.3.sequence", tr("وكلاء يشتغلون كفريق", "Agents that work as a team"),
                                tr("مشرف يوزّع المهام، وكل وكيل يشتغل على تخصصه", "A supervisor delegates, each agent does its part"))
                        feature("wrench.and.screwdriver", tr("أدوات ومهارات و MCP", "Tools, skills and MCP"),
                                tr("بحث، قراءة صفحات، حاسبة، ذاكرة، وخوادم MCP بعيدة", "Search, web reading, calculator, memory and remote MCP"))
                        feature("key.horizontal", tr("مفاتيحك في Keychain", "Your keys stay in Keychain"),
                                tr("المفتاح ينحفظ بجهازك وما يروح إلا للمزوّد نفسه", "Keys stay on this device and only go to the provider"))
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 12)
                    Button {
                        store.settings.onboarded = true
                        store.save()
                    } label: {
                        Text(tr("يلا نبدأ", "Let's go"))
                    }
                    .buttonStyle(GoldButtonStyle())
                    .padding(.top, 8)
                    Text(tr("الاستهلاك يُحسب عليك من المزوّد مباشرة. ما نخزّن شي على سيرفرات.",
                            "Usage is billed by your provider directly. Nothing is stored on our servers."))
                        .font(.plex(12, relativeTo: .caption))
                        .foregroundStyle(Palette.faint)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
        }
        .onAppear { withAnimation(Motion.soft.delay(0.05)) { appeared = true } }
    }

    private func feature(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.gold)
                .frame(width: 42, height: 42)
                .background(Palette.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.plex(16, .semibold))
                Text(subtitle).font(.plex(14)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(radius: 18, padding: 14)
    }
}
