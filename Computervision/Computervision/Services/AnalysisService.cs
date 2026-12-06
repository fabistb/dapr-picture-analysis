using Azure.Core;
using Microsoft.Azure.CognitiveServices.Vision.ComputerVision;
using Microsoft.Azure.CognitiveServices.Vision.ComputerVision.Models;
using Microsoft.Rest;

namespace Computervision.Services;

public class AnalysisService : IAnalysisService
{
    private readonly IConfiguration _configuration;
    private readonly TokenCredential _credential;

    public AnalysisService(IConfiguration configuration, TokenCredential credential)
    {
        _configuration = configuration;
        _credential = credential;
    }
    
    public async Task<List<Category>> AnalyzeImage(string base64)
    {
        var token = await _credential.GetTokenAsync(
            new TokenRequestContext(["https://cognitiveservices.azure.com/.default"]), CancellationToken.None);

        var client = new ComputerVisionClient(new TokenCredentials(token.Token))
        {
            Endpoint = _configuration["COGNITIVE_SERVICE_URL"]
        };

        var visualFeatureTypes = new List<VisualFeatureTypes?>
        {
            VisualFeatureTypes.Categories
        };
        
        var stream = new MemoryStream(Convert.FromBase64String(base64));
        var analysisResult  = await client.AnalyzeImageInStreamAsync(stream, visualFeatureTypes);
        
        return  analysisResult.Categories.ToList();
    }
}